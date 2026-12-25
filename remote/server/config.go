package main

import (
	"crypto/rand"
	"encoding/hex"
	"errors"
	"net"
	"os"
	"path/filepath"
	"regexp"
)

var projectPattern = regexp.MustCompile("^[a-zA-Z0-9_-]{1,64}$")
var tokenPattern = regexp.MustCompile("^[!-~]{32,}$")

func lanAddress() (net.IP, error) {
	interfaces, err := net.Interfaces()
	if err != nil {
		return nil, err
	}
	var candidates []net.IP
	for _, iface := range interfaces {
		if iface.Flags&net.FlagUp == 0 || iface.Flags&net.FlagBroadcast == 0 {
			continue
		}
		addrs, err := iface.Addrs()
		if err != nil {
			return nil, err
		}
		for _, addr := range addrs {
			if n, ok := addr.(*net.IPNet); ok && n.IP.To4() != nil && n.IP.IsPrivate() {
				candidates = append(candidates, n.IP)
			}
		}
	}
	if len(candidates) == 1 {
		return candidates[0], nil
	}
	// Ask the OS which source address it would route through. No datagram is sent.
	if len(candidates) > 1 {
		if conn, err := net.Dial("udp4", "192.0.2.1:80"); err == nil {
			defer conn.Close()
			for _, ip := range candidates {
				if ip.Equal(conn.LocalAddr().(*net.UDPAddr).IP) {
					return ip, nil
				}
			}
		}
	}
	return nil, errors.New("cannot select a LAN address; use --host with a private IPv4 address")
}

func defaultStorage() (string, error) {
	root, err := os.UserCacheDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(root, "xcas", "server"), nil
}

// Only an explicitly anonymous server on a specific private IPv4 address can
// accept cleartext LAN connections. Never configure credentials on that listener.
func (h *handler) validate(ip net.IP, tls bool) error {
	if !projectPattern.MatchString(h.project) || (h.anonymous != "none" && h.anonymous != "read" && h.anonymous != "read-write") {
		return errors.New("invalid XCAS_PROJECT or --anonymous permission")
	}
	if (h.readToken != "" && !tokenPattern.MatchString(h.readToken)) ||
		(h.writeToken != "" && (!tokenPattern.MatchString(h.writeToken) || h.writeToken == h.readToken)) {
		return errors.New("use distinct tokens of at least 32 visible ASCII characters")
	}
	hasTokens := h.readToken != "" || h.writeToken != ""
	if !ip.IsLoopback() {
		if !tls && !(ip.To4() != nil && ip.IsPrivate() && h.anonymous != "none" && !hasTokens) {
			return errors.New("use TLS outside loopback except for anonymous-only private IPv4 listeners")
		}
		if !hasTokens && h.anonymous == "none" {
			return errors.New("configure a token or explicit anonymous access")
		}
	}
	return nil
}

// The project directory is private and locked by openStorage. Never log the secret.
func localToken(path string) (string, error) {
	info, err := os.Lstat(path)
	if os.IsNotExist(err) {
		var secret [32]byte
		if _, err = rand.Read(secret[:]); err != nil {
			return "", err
		}
		token := hex.EncodeToString(secret[:])
		f, err := os.OpenFile(path, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
		if err != nil {
			return "", err
		}
		_, err = f.WriteString(token + "\n")
		err = errors.Join(err, f.Close())
		if err != nil {
			os.Remove(path)
		}
		return token, err
	}
	if err != nil {
		return "", err
	}
	if !info.Mode().IsRegular() || info.Mode().Perm() != 0600 || info.Size() != 65 {
		return "", errors.New("invalid local token file or permissions (expected 0600)")
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return "", err
	}
	if len(data) != 65 || data[64] != '\n' || !tokenPattern.Match(data[:64]) {
		return "", errors.New("invalid local token file")
	}
	return string(data[:64]), nil
}
