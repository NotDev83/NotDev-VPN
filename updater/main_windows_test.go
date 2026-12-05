//go:build windows

package main

import (
	"bufio"
	"fmt"
	"net"
	"path/filepath"
	"strings"
	"testing"
)

func TestSafeInstallPath(t *testing.T) {
	root := filepath.Clean("C:\\Program Files\\NotDev VPN")
	for _, bad := range []string{"..\\outside.exe", "folder\\..\\..\\outside.exe", "/absolute.exe", "C:\\outside.exe", "folder:stream"} {
		if _, _, err := safeInstallPath(root, bad); err == nil {
			t.Fatalf("expected unsafe path %q to be rejected", bad)
		}
	}
	for _, good := range []string{"NotDev-VPN.exe", "assets\\geoip.dat", "data/sub/file.bin"} {
		if _, full, err := safeInstallPath(root, good); err != nil {
			t.Fatalf("safe path %q rejected: %v", good, err)
		} else if !filepath.IsAbs(full) {
			t.Fatalf("path %q was not made absolute", good)
		}
	}
}

func TestDigestValidation(t *testing.T) {
	if !validDigest("9c56cc51b374c3ba189210d5b6d4bf57790d351c96c47c02190ecf1e430635ab") {
		t.Fatal("valid digest rejected")
	}
	if validDigest("not-a-hash") {
		t.Fatal("invalid digest accepted")
	}
}

func TestShutdownHandshake(t *testing.T) {
	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	token := strings.Repeat("a", 64)
	serverErr := make(chan error, 1)
	go func() {
		connection, err := listener.Accept()
		if err != nil {
			serverErr <- err
			return
		}
		defer connection.Close()
		line, err := bufio.NewReader(connection).ReadString('\n')
		if err != nil {
			serverErr <- err
			return
		}
		if line != "PREPARE "+token+"\n" {
			serverErr <- fmt.Errorf("unexpected request %q", line)
			return
		}
		_, err = fmt.Fprintln(connection, "READY")
		serverErr <- err
	}()
	port := listener.Addr().(*net.TCPAddr).Port
	if err := requestAppShutdown(options{controlPort: port, token: token}); err != nil {
		t.Fatal(err)
	}
	if err := <-serverErr; err != nil {
		t.Fatal(err)
	}
}
