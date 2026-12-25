package main

import (
	"crypto/sha256"
	"fmt"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
)

const (
	read   = "0123456789abcdef0123456789abcdef"
	write  = "fedcba9876543210fedcba9876543210"
	gradle = "/gradle/demo/" + read
	kv     = "/kv/demo/" + write + read
)

func server(t *testing.T, root string, max int64) *handler {
	t.Helper()
	s, err := openStorage(root, "demo", max, 64)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.dir.Close() })
	return &handler{store: s, project: "demo", readToken: read, writeToken: write}
}

func request(h *handler, method, path, token, body string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(method, path, strings.NewReader(body))
	if token != "" {
		req.SetBasicAuth("xcas", token)
	}
	w := httptest.NewRecorder()
	h.ServeHTTP(w, req)
	return w
}

func TestPermissionsAndKeys(t *testing.T) {
	h := server(t, t.TempDir(), 1024)
	cas := fmt.Sprintf("/cas/demo/%x", sha256.Sum256([]byte("abc")))
	for _, tt := range []struct {
		method, path, token, body string
		status                    int
		want                      string
	}{
		{"GET", "/permissions/demo", "", "", 401, ""},
		{"GET", "/permissions/demo", read, "", 200, "read"},
		{"GET", "/permissions/demo", write, "", 200, "read-write"},
		{"GET", "/permissions/other", read, "", 404, ""},
		{"PUT", "/permissions/demo", write, "", 405, ""},
		{"GET", gradle, "", "", 401, ""},
		{"PUT", gradle, "bad", "abc", 401, ""},
		{"PUT", gradle, read, "abc", 403, ""},
		{"DELETE", gradle, write, "", 405, ""},
		{"GET", gradle, read, "", 404, ""},
		{"PUT", "/gradle/other/" + read, write, "", 404, ""},
		{"PUT", "/gradle/demo/../" + read, write, "", 404, ""},
		{"PUT", "/gradle/demo/%2F" + read, write, "", 404, ""},
		{"PUT", "/kv/demo/" + read, write, "", 404, ""},
		{"PUT", "/cas/demo/" + read, write, "", 404, ""},
		{"PUT", gradle, write, strings.Repeat("x", 65), 413, ""},
		{"PUT", gradle, write, "abc", 201, ""},
		{"PUT", gradle, write, "different", 204, ""},
		{"GET", gradle, read, "", 200, "abc"},
		{"PUT", gradle + read, write, "long", 201, ""},
		{"GET", gradle + read, write, "", 200, "long"},
		{"PUT", cas, write, "bad", 400, ""},
		{"GET", cas, read, "", 404, ""},
		{"PUT", cas, write, "abc", 201, ""},
		{"GET", cas, read, "", 200, "abc"},
		{"PUT", kv, write, "", 201, ""},
		{"GET", kv, read, "", 200, ""},
		{"PUT", kv, write, "next graph", 204, ""},
		{"GET", kv, read, "", 200, "next graph"},
	} {
		w := request(h, tt.method, tt.path, tt.token, tt.body)
		if w.Code != tt.status || w.Body.String() != tt.want {
			t.Errorf("%s %s got %d %q, want %d %q", tt.method, tt.path, w.Code, w.Body.String(), tt.status, tt.want)
		}
	}
}

func TestAnonymousPermissions(t *testing.T) {
	h := server(t, t.TempDir(), 1024)
	for _, tt := range []struct {
		anonymous, token string
		status           int
		want             string
	}{
		{"read", "", 200, "read"},
		{"read", write, 200, "read-write"},
		{"read-write", "", 200, "read-write"},
		{"read-write", read, 200, "read"},
		{"read-write", "bad", 401, ""},
	} {
		h.anonymous = tt.anonymous
		w := request(h, "GET", "/permissions/demo", tt.token, "")
		if w.Code != tt.status || w.Body.String() != tt.want || w.Header().Get("Cache-Control") != "no-store" {
			t.Errorf("anonymous %s: got %d %q, want %d %q", tt.anonymous, w.Code, w.Body.String(), tt.status, tt.want)
		}
	}
}

func TestPersistenceEvictionAndRepair(t *testing.T) {
	root := t.TempDir()
	h := server(t, root, 100)
	if other, err := openStorage(root, "demo", 100, 64); err == nil {
		other.dir.Close()
		t.Fatal("second writer allowed")
	}
	cas := fmt.Sprintf("/cas/demo/%x", sha256.Sum256([]byte("abc")))
	for _, path := range []string{cas, kv} {
		if w := request(h, "PUT", path, write, "abc"); w.Code != 201 {
			t.Fatal(w.Code)
		}
	}
	if err := h.store.dir.Close(); err != nil {
		t.Fatal(err)
	}
	h = server(t, root, 100)
	if w := request(h, "GET", kv, read, ""); w.Body.String() != "abc" {
		t.Fatal("missing after restart")
	}
	if w := request(h, "PUT", gradle, write, "abc"); w.Code != 201 {
		t.Fatal(w.Code)
	}
	if w := request(h, "GET", kv, read, ""); w.Code != 404 {
		t.Fatal("expected KV eviction")
	}
	if w := request(h, "GET", cas, read, ""); w.Code != 200 {
		t.Fatal("unexpected CAS eviction")
	}
	file := filepath.Join(h.store.dir.Name(), "gradle-"+read)
	if err := os.WriteFile(file, make([]byte, 35), 0600); err != nil {
		t.Fatal(err)
	}
	if w := request(h, "GET", gradle, read, ""); w.Code != 404 {
		t.Fatal("served corrupt file")
	}
	if w := request(h, "PUT", gradle, write, "new"); w.Code != 201 {
		t.Fatal(w.Code)
	}
	if w := request(h, "GET", gradle, read, ""); w.Body.String() != "new" {
		t.Fatal("repair failed")
	}
}

func TestConcurrentWriters(t *testing.T) {
	h := server(t, t.TempDir(), 1024)
	var wg sync.WaitGroup
	winners := make(chan string, 16)
	for i := range 16 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			data := strings.Repeat(string(rune('a'+i)), 64)
			switch w := request(h, "PUT", gradle, write, data); w.Code {
			case 201:
				winners <- data
			case 204:
			default:
				t.Errorf("unexpected status %d", w.Code)
			}
		}()
	}
	wg.Wait()
	if len(winners) != 1 {
		t.Fatalf("got %d winners", len(winners))
	}
	if w := request(h, "GET", gradle, read, ""); w.Body.String() != <-winners {
		t.Fatal("partial or overwritten cache entry")
	}
}

func TestAnonymousAccess(t *testing.T) {
	h := server(t, t.TempDir(), 1024)
	h.anonymous = "read"
	if request(h, "PUT", gradle, "", "x").Code != 403 {
		t.Fatal("anonymous upload")
	}
	if request(h, "PUT", gradle, write, "x").Code != 201 || request(h, "GET", gradle, "", "").Body.String() != "x" {
		t.Fatal("anonymous read")
	}
	h.anonymous = "read-write"
	if request(h, "PUT", gradle, "", "x").Code != 204 || request(h, "PUT", gradle, read, "x").Code != 403 || request(h, "GET", gradle, "invalid", "").Code != 401 {
		t.Fatal("explicit credentials must override anonymous permissions")
	}
	h.readToken, h.writeToken = "", ""
	if request(h, "PUT", gradle+read, "", "ok").Code != 201 {
		t.Fatal("anonymous only")
	}
}
