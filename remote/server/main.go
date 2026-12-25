// xcas-server serves one project's Gradle and Xcode build caches.
package main

import (
	"crypto/sha256"
	"crypto/subtle"
	"crypto/tls"
	"flag"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

type handler struct {
	store                          *storage
	project, readToken, writeToken string
	anonymous                      string
}

func main() {
	if len(os.Args) < 2 || os.Args[1] != "serve" {
		log.Fatal("usage: xcas-server serve [--lan | --public] [--storage DIR] [--port PORT] [--host IP] [--cert FILE --key FILE]")
	}
	flags := flag.NewFlagSet("serve", flag.ExitOnError)
	lan := flags.Bool("lan", false, "trusted LAN only: private IPv4, anonymous read-write by default")
	public := flags.Bool("public", false, "listen on 0.0.0.0; requires TLS and XCAS_READ_TOKEN or XCAS_WRITE_TOKEN, no anonymous access")
	anonymous := flags.String("anonymous", "none", "anonymous access: none, read or read-write")
	dir := flags.String("storage", "", "storage directory (default: user cache directory/xcas/server)")
	host := flags.String("host", "127.0.0.1", "listen IP (overrides --lan auto-detection)")
	port := flags.Int("port", 45931, "listen port")
	cert := flags.String("cert", "", "TLS certificate chain")
	key := flags.String("key", "", "TLS private key")
	total := flags.Int64("max-bytes", 10<<30, "maximum stored bytes per project")
	limit := flags.Int64("max-entry-bytes", 256<<20, "maximum upload size in bytes")
	flags.Parse(os.Args[2:])
	if flags.NArg() != 0 || *port < 0 || *port > 65535 || *limit <= 0 || *total-sha256.Size < *limit || *total <= 0 {
		log.Fatal("invalid arguments; see serve --help")
	}
	explicit := make(map[string]bool)
	flags.Visit(func(f *flag.Flag) { explicit[f.Name] = true })
	ip := net.ParseIP(*host)
	if ip == nil || (*cert == "") != (*key == "") {
		log.Fatal("use a listen IP and supply --cert and --key together")
	}
	h := handler{project: os.Getenv("XCAS_PROJECT"), readToken: os.Getenv("XCAS_READ_TOKEN"), writeToken: os.Getenv("XCAS_WRITE_TOKEN"), anonymous: *anonymous}
	if h.project == "" {
		h.project = "default"
	}
	if *public {
		if *lan || explicit["host"] || *cert == "" || h.anonymous != "none" || (h.readToken == "" && h.writeToken == "") {
			log.Fatal("--public requires --cert, --key and XCAS_READ_TOKEN or XCAS_WRITE_TOKEN; incompatible with --lan, --host or anonymous access")
		}
		ip = net.IPv4zero
	}
	if *lan {
		if !explicit["host"] {
			var err error
			ip, err = lanAddress()
			if err != nil {
				log.Fatal(err)
			}
		}
		if ip.To4() == nil || !ip.IsPrivate() {
			log.Fatal("--lan requires a private IPv4 address")
		}
		if !explicit["anonymous"] {
			h.anonymous = "read-write"
		}
	}
	if err := h.validate(ip, *cert != ""); err != nil {
		log.Fatal(err)
	}
	if *dir == "" {
		root, err := defaultStorage()
		if err != nil {
			log.Fatal(err)
		}
		*dir = root
	}
	s, err := openStorage(*dir, h.project, *total, *limit)
	if err != nil {
		log.Fatal(err)
	}
	h.store = s
	if h.readToken == "" && h.writeToken == "" && h.anonymous == "none" {
		path := filepath.Join(s.dir.Name(), "local.token")
		h.writeToken, err = localToken(path)
		if err != nil {
			log.Fatal(err)
		}
		log.Printf("local read/write token file: %s", path)
	}
	srv := &http.Server{
		Handler:           &h,
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       5 * time.Minute,
		WriteTimeout:      5 * time.Minute,
		IdleTimeout:       time.Minute,
		MaxHeaderBytes:    16 << 10,
		TLSConfig:         &tls.Config{MinVersion: tls.VersionTLS12},
	}
	network := "tcp"
	if *public {
		network = "tcp4" // A wildcard TCP listener can otherwise also accept IPv6.
	}
	listener, err := net.Listen(network, net.JoinHostPort(ip.String(), strconv.Itoa(*port)))
	if err != nil {
		log.Fatal(err)
	}
	log.Printf("listening on %s", listener.Addr())
	if *lan {
		scheme := "http"
		if *cert != "" {
			scheme = "https"
		}
		log.Printf("connect: %s://%s (project: %s, anonymous: %s; trusted LAN only)", scheme, listener.Addr(), h.project, h.anonymous)
	}
	if *cert != "" {
		log.Fatal(srv.ServeTLS(listener, *cert, *key))
	}
	log.Fatal(srv.Serve(listener))
}

func (h *handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	canWrite := h.anonymous == "read-write"
	canRead := canWrite || h.anonymous == "read"
	if auth := r.Header.Values("Authorization"); len(auth) != 0 {
		user, password, ok := r.BasicAuth()
		valid := len(auth) == 1 && ok && user == "xcas" && password != ""
		canWrite = valid && subtle.ConstantTimeCompare([]byte(password), []byte(h.writeToken)) == 1
		canRead = valid && subtle.ConstantTimeCompare([]byte(password), []byte(h.readToken)) == 1
	}
	if !canWrite && !canRead {
		w.Header().Set("WWW-Authenticate", `Basic realm="xcas"`)
		w.WriteHeader(http.StatusUnauthorized)
		return
	}
	path := r.URL.EscapedPath()
	if path == "/permissions/"+h.project {
		if r.Method != http.MethodGet {
			w.Header().Set("Allow", "GET")
			w.WriteHeader(http.StatusMethodNotAllowed)
			return
		}
		permission := "read"
		if canWrite {
			permission = "read-write"
		}
		io.WriteString(w, permission)
		return
	}
	parts := strings.Split(path, "/")
	if len(parts) != 4 || parts[2] != h.project {
		w.WriteHeader(http.StatusNotFound)
		return
	}
	name := parts[1] + "-" + strings.ToLower(parts[3])
	if !entryPattern.MatchString(name) {
		w.WriteHeader(http.StatusNotFound)
		return
	}
	switch r.Method {
	case http.MethodGet:
		file, size, err := h.store.get(name)
		if err != nil {
			w.WriteHeader(http.StatusNotFound)
			return
		}
		defer file.Close()
		w.Header().Set("Content-Type", "application/octet-stream")
		w.Header().Set("Content-Length", strconv.FormatInt(size, 10))
		w.WriteHeader(http.StatusOK)
		io.Copy(w, file)
	case http.MethodPut:
		if !canWrite {
			w.WriteHeader(http.StatusForbidden)
			return
		}
		status, err := h.store.put(name, http.MaxBytesReader(w, r.Body, h.store.limit))
		if err != nil {
			log.Printf("storage: %v", err)
			status = http.StatusInternalServerError
		}
		w.WriteHeader(status)
	default:
		w.Header().Set("Allow", "GET, PUT")
		w.WriteHeader(http.StatusMethodNotAllowed)
	}
}
