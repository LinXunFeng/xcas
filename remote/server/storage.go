package main

import (
	"bytes"
	"crypto/sha256"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strings"
	"sync"
	"syscall"
)

type storage struct {
	dir              *os.File
	max, limit, used int64
	mu               sync.Mutex
	uploads          chan struct{}
}

var entryPattern = regexp.MustCompile("^(gradle-[0-9a-f]{32}|(gradle|cas|kv)-[0-9a-f]{64})$")

func openStorage(root, project string, max, limit int64) (*storage, error) {
	path := filepath.Join(root, "xcas-"+project)
	if err := os.MkdirAll(path, 0700); err != nil {
		return nil, err
	}
	info, err := os.Lstat(path)
	if err != nil {
		return nil, err
	}
	if !info.IsDir() || info.Mode().Perm()&0077 != 0 {
		return nil, fmt.Errorf("%s must be a private directory (0700)", path)
	}
	// On case-insensitive volumes MkdirAll can silently reuse another project's
	// directory. Require the exact on-disk name before opening its token or data.
	entries, err := os.ReadDir(root)
	if err != nil {
		return nil, err
	}
	if !slices.ContainsFunc(entries, func(entry os.DirEntry) bool { return entry.Name() == filepath.Base(path) }) {
		return nil, fmt.Errorf("project directory case mismatch: %s", path)
	}
	dir, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	if err = syscall.Flock(int(dir.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		dir.Close()
		return nil, err
	}
	s := &storage{dir: dir, max: max, limit: limit, uploads: make(chan struct{}, 4)}
	if err = s.trim(0); err != nil {
		dir.Close()
		return nil, err
	}
	return s, nil
}

// Reconcile on startup and trim in batches when full. Remove KV references
// before CAS objects. Clients must still tolerate independent object misses.
func (s *storage) trim(incoming int64) error {
	entries, err := os.ReadDir(s.dir.Name())
	if err != nil {
		return err
	}
	var files []os.FileInfo
	var used int64
	for _, e := range entries {
		name := e.Name()
		if incoming == 0 && strings.HasPrefix(name, ".upload-") {
			if err := os.Remove(filepath.Join(s.dir.Name(), name)); err != nil {
				return err
			}
		}
		if !entryPattern.MatchString(name) {
			continue
		}
		info, err := e.Info()
		if err != nil {
			return err
		}
		if !info.Mode().IsRegular() {
			return fmt.Errorf("invalid cache file %s", name)
		}
		files = append(files, info)
		used += info.Size()
	}
	s.used = used
	if s.used <= s.max-incoming {
		return nil
	}
	sort.Slice(files, func(i, j int) bool {
		a, b := files[i], files[j]
		ak, bk := strings.HasPrefix(a.Name(), "kv-"), strings.HasPrefix(b.Name(), "kv-")
		if ak != bk {
			return ak
		}
		return a.ModTime().Before(b.ModTime())
	})
	for _, f := range files {
		if err := os.Remove(filepath.Join(s.dir.Name(), f.Name())); err != nil {
			return err
		}
		s.used -= f.Size()
		if s.used <= s.max-incoming-s.max/10 {
			break
		}
	}
	return nil
}

// A single rename publishes both checksum and data. Verify the same open
// descriptor we serve, even if eviction unlinks it during a download.
func (s *storage) get(name string) (*os.File, int64, error) {
	path := filepath.Join(s.dir.Name(), name)
	info, err := os.Lstat(path)
	if err != nil {
		return nil, 0, err
	}
	if !info.Mode().IsRegular() {
		return nil, 0, fmt.Errorf("invalid cache file %s", name)
	}
	if info.Size()-sha256.Size > s.limit {
		return nil, 0, os.ErrInvalid
	}
	f, err := os.Open(path)
	if err != nil {
		return nil, 0, err
	}
	var header [sha256.Size]byte
	if _, err = io.ReadFull(f, header[:]); err != nil {
		f.Close()
		return nil, 0, err
	}
	hash := sha256.New()
	size, err := io.Copy(hash, f)
	if err == nil && (!bytes.Equal(header[:], hash.Sum(nil)) || !digestMatches(name, header[:])) {
		err = os.ErrInvalid
	}
	if err == nil {
		_, err = f.Seek(sha256.Size, io.SeekStart)
	}
	if err != nil {
		f.Close()
		return nil, 0, err
	}
	return f, size, nil
}

func (s *storage) put(name string, body io.Reader) (int, error) {
	s.uploads <- struct{}{}
	defer func() { <-s.uploads }()
	tmp, err := os.CreateTemp(s.dir.Name(), ".upload-")
	if err != nil {
		return 0, err
	}
	defer os.Remove(tmp.Name())
	defer tmp.Close()
	if _, err = tmp.Seek(sha256.Size, io.SeekStart); err != nil {
		return 0, err
	}
	hash := sha256.New()
	n, err := io.Copy(io.MultiWriter(tmp, hash), body)
	if err != nil {
		var tooLarge *http.MaxBytesError
		if errors.As(err, &tooLarge) {
			return http.StatusRequestEntityTooLarge, nil
		}
		if errors.Is(err, io.ErrUnexpectedEOF) {
			return http.StatusBadRequest, nil
		}
		return 0, err
	}
	sum := hash.Sum(nil)
	if !digestMatches(name, sum) {
		return http.StatusBadRequest, nil
	}
	if _, err = tmp.WriteAt(sum, 0); err != nil {
		return 0, err
	}
	if err = tmp.Close(); err != nil {
		return 0, err
	}

	s.mu.Lock()
	defer s.mu.Unlock()
	path := filepath.Join(s.dir.Name(), name)
	var replaced int64
	if existing, oldSize, err := s.get(name); err == nil {
		existing.Close()
		if !strings.HasPrefix(name, "kv-") {
			return http.StatusNoContent, nil
		}
		// A rebuild can produce a different graph after a referenced object
		// is lost. Publish the new index atomically so future lookups recover.
		replaced = oldSize + sha256.Size
	} else if !os.IsNotExist(err) {
		if err != os.ErrInvalid && err != io.EOF && err != io.ErrUnexpectedEOF {
			return 0, err
		}
		if err = os.Remove(path); err != nil {
			return 0, err
		}
		// Damage may have changed the file size. Recount before committing.
		s.used = s.max
	}
	size := n + sha256.Size
	if s.used-replaced > s.max-size {
		if err = s.trim(size); err != nil {
			return 0, err
		}
		if replaced != 0 {
			if _, err := os.Lstat(path); os.IsNotExist(err) {
				replaced = 0
			} else if err != nil {
				return 0, err
			}
		}
	}
	if err = os.Rename(tmp.Name(), path); err != nil {
		return 0, err
	}
	s.used += size - replaced
	if replaced != 0 {
		return http.StatusNoContent, nil
	}
	return http.StatusCreated, nil
}

func digestMatches(name string, sum []byte) bool {
	return !strings.HasPrefix(name, "cas-") || name == fmt.Sprintf("cas-%x", sum)
}
