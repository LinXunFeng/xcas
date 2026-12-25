package main

import (
	"net"
	"os"
	"path/filepath"
	"runtime"
	"testing"
)

func TestDefaultStorage(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("XDG_CACHE_HOME", "")
	base := ".cache"
	if runtime.GOOS == "darwin" {
		base = "Library/Caches"
	}
	dir, err := defaultStorage()
	if err != nil || dir != filepath.Join(home, base, "xcas/server") {
		t.Fatalf("storage: %s %v", dir, err)
	}
}

func TestLocalToken(t *testing.T) {
	path := filepath.Join(t.TempDir(), "local.token")
	token, err := localToken(path)
	if err != nil || len(token) != 64 {
		t.Fatal("failed to generate token", err)
	}
	if second, err := localToken(path); err != nil || second != token {
		t.Fatal("token changed across restarts", err)
	}
	if err := os.Chmod(path, 0644); err != nil {
		t.Fatal(err)
	}
	if _, err := localToken(path); err == nil {
		t.Fatal("accepted exposed token")
	}
	link := path + ".link"
	if err := os.Symlink(path, link); err != nil {
		t.Fatal(err)
	}
	if _, err := localToken(link); err == nil {
		t.Fatal("followed symlink")
	}
}

func TestListenerPolicy(t *testing.T) {
	for _, tt := range []struct {
		host, anonymous, reader, writer string
		tls, allowed                    bool
	}{
		{"127.0.0.1", "none", "", "", false, true},
		{"127.0.0.1", "read", "", "", false, true},
		{"127.0.0.1", "bad", "", "", false, false},
		{"127.0.0.1", "none", read, read, false, false},
		{"127.0.0.1", "none", "bad", "", false, false},
		{"192.168.1.1", "read-write", "", "", false, true},
		{"172.16.1.1", "read", "", "", false, true},
		{"10.0.1.1", "none", "", "", false, false},
		{"10.0.1.1", "read", "", write, false, false},
		{"10.0.1.1", "read", "", write, true, true},
		{"0.0.0.0", "read-write", "", "", false, false},
		{"0.0.0.0", "none", "", "", true, false},
		{"0.0.0.0", "none", read, "", true, true},
		{"192.0.2.1", "read-write", "", "", false, false},
	} {
		h := handler{project: "default", anonymous: tt.anonymous, readToken: tt.reader, writeToken: tt.writer}
		if err := h.validate(net.ParseIP(tt.host), tt.tls); (err == nil) != tt.allowed {
			t.Errorf("%s %s TLS %t: %v", tt.host, tt.anonymous, tt.tls, err)
		}
	}
}

func TestProjectCaseIsolation(t *testing.T) {
	root := t.TempDir()
	first, err := openStorage(root, "App", 1024, 64)
	if err != nil {
		t.Fatal(err)
	}
	original, err := first.dir.Stat()
	if err != nil {
		t.Fatal(err)
	}
	first.dir.Close()
	_, aliasErr := os.Stat(filepath.Join(root, "xcas-app"))
	other, err := openStorage(root, "app", 1024, 64)
	if aliasErr == nil {
		if err == nil {
			other.dir.Close()
			t.Fatal("reopened another project's directory")
		}
		return
	}
	if err != nil {
		t.Fatal(err)
	}
	defer other.dir.Close()
	info, err := other.dir.Stat()
	if err != nil || os.SameFile(original, info) {
		t.Fatal("project storage was shared")
	}
}
