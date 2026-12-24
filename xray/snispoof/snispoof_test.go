package snispoof

import (
	"context"
	"io"
	"net"
	"testing"

	xnet "github.com/xtls/xray-core/common/net"
)

func TestForwarderRelaysBothDirections(t *testing.T) {
	target, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer target.Close()

	serverDone := make(chan error, 1)
	go func() {
		conn, acceptErr := target.Accept()
		if acceptErr != nil {
			serverDone <- acceptErr
			return
		}
		defer conn.Close()
		payload := make([]byte, 5)
		if _, readErr := io.ReadFull(conn, payload); readErr != nil {
			serverDone <- readErr
			return
		}
		if string(payload) != "hello" {
			serverDone <- io.ErrUnexpectedEOF
			return
		}
		_, writeErr := conn.Write([]byte("world"))
		serverDone <- writeErr
	}()

	server, err := start(
		Config{Listen: "127.0.0.1:0", Connect: target.Addr().String()},
		func(conn net.Conn) (net.Conn, error) { return conn, nil },
		func(ctx context.Context, dst xnet.Destination) (net.Conn, error) {
			return (&net.Dialer{}).DialContext(ctx, "tcp", dst.NetAddr())
		},
	)
	if err != nil {
		t.Fatal(err)
	}
	defer server.Stop()

	client, err := net.Dial("tcp", server.listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	defer client.Close()
	if _, err := client.Write([]byte("hello")); err != nil {
		t.Fatal(err)
	}
	response := make([]byte, 5)
	if _, err := io.ReadFull(client, response); err != nil {
		t.Fatal(err)
	}
	if string(response) != "world" {
		t.Fatalf("response = %q, want world", response)
	}
	if err := <-serverDone; err != nil {
		t.Fatal(err)
	}
}

func TestForwarderRejectsInvalidConnectEndpoint(t *testing.T) {
	_, err := start(
		Config{Listen: "127.0.0.1:0", Connect: "not-an-endpoint"},
		func(conn net.Conn) (net.Conn, error) { return conn, nil },
		nil,
	)
	if err == nil {
		t.Fatal("expected invalid Connect endpoint to fail")
	}
}
