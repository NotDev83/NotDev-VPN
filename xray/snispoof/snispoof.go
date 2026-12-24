// Package snispoof provides the Worker-only TCP forwarder used by BPB-style SNI spoofing.
package snispoof

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"sync"
	"sync/atomic"
	"time"

	"github.com/sagernet/sing-box/common/tlsspoof"
	xlog "github.com/xtls/xray-core/common/log"
	xnet "github.com/xtls/xray-core/common/net"
	"github.com/xtls/xray-core/transport/internet"
)

const dialTimeout = 20 * time.Second

type Config struct {
	Listen  string `json:"listen"`
	Connect string `json:"connect"`
	SNI     string `json:"sni"`
	Method  string `json:"method,omitempty"`
}

type wrapFunc func(net.Conn) (net.Conn, error)
type dialFunc func(context.Context, xnet.Destination) (net.Conn, error)

type Server struct {
	listener net.Listener
	target   xnet.Destination
	wrap     wrapFunc
	dial     dialFunc
	ctx      context.Context
	cancel   context.CancelFunc
	wg       sync.WaitGroup
	connMu   sync.Mutex
	conns    map[net.Conn]struct{}
	lastID   atomic.Uint64
}

func Start(c Config) (*Server, error) {
	if !tlsspoof.PlatformSupported {
		return nil, errors.New("Worker SNI Spoof is not supported on this platform")
	}
	if c.SNI == "" {
		return nil, errors.New("Fake SNI is required")
	}
	method, err := tlsspoof.ParseMethod(c.Method)
	if err != nil {
		return nil, err
	}
	return start(c, func(conn net.Conn) (net.Conn, error) {
		return tlsspoof.NewConn(conn, method, c.SNI)
	}, func(ctx context.Context, target xnet.Destination) (net.Conn, error) {
		return internet.DialSystem(ctx, target, nil)
	})
}

func start(c Config, wrap wrapFunc, dial dialFunc) (*Server, error) {
	target, err := xnet.ParseDestination("tcp:" + c.Connect)
	if err != nil || target.Port == 0 {
		return nil, fmt.Errorf("invalid Worker Connect endpoint %q", c.Connect)
	}
	if c.Listen == "" {
		c.Listen = "127.0.0.1:10443"
	}
	listener, err := net.Listen("tcp", c.Listen)
	if err != nil {
		return nil, fmt.Errorf("listen for Worker SNI Spoof on %s: %w", c.Listen, err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	s := &Server{
		listener: listener,
		target:   target,
		wrap:     wrap,
		dial:     dial,
		ctx:      ctx,
		cancel:   cancel,
		conns:    make(map[net.Conn]struct{}),
	}
	s.wg.Add(1)
	go s.serve()
	return s, nil
}

func (s *Server) track(conn net.Conn) bool {
	s.connMu.Lock()
	defer s.connMu.Unlock()
	if s.ctx.Err() != nil {
		_ = conn.Close()
		return false
	}
	s.conns[conn] = struct{}{}
	return true
}

func (s *Server) untrack(conn net.Conn) {
	s.connMu.Lock()
	delete(s.conns, conn)
	s.connMu.Unlock()
}

func (s *Server) serve() {
	defer s.wg.Done()
	for {
		client, err := s.listener.Accept()
		if err != nil {
			if s.ctx.Err() != nil || errors.Is(err, net.ErrClosed) {
				return
			}
			logf(xlog.Severity_Warning, "accept failed: %v", err)
			continue
		}
		if !s.track(client) {
			return
		}
		s.wg.Add(1)
		go s.handle(client)
	}
}

type copied struct {
	up    bool
	bytes int64
	err   error
}

func (s *Server) handle(client net.Conn) {
	defer s.wg.Done()
	defer func() {
		s.untrack(client)
		_ = client.Close()
	}()
	id, started := s.lastID.Add(1), time.Now()
	ctx, cancel := context.WithTimeout(s.ctx, dialTimeout)
	defer cancel()

	server, err := s.dial(ctx, s.target)
	if err != nil {
		if s.ctx.Err() == nil {
			logf(xlog.Severity_Warning, "#%d dial %s failed: %v", id, s.target.NetAddr(), err)
		}
		return
	}
	if !s.track(server) {
		_ = server.Close()
		return
	}
	defer func() {
		s.untrack(server)
		_ = server.Close()
	}()

	spoofed, err := s.wrap(server)
	if err != nil {
		logf(xlog.Severity_Warning, "#%d spoofer failed: %v", id, err)
		return
	}
	logf(xlog.Severity_Debug, "#%d connected %s -> %s", id, server.LocalAddr(), server.RemoteAddr())

	done := make(chan copied, 2)
	relay := func(up bool, dst io.Writer, src io.Reader) {
		n, copyErr := io.Copy(dst, src)
		done <- copied{up: up, bytes: n, err: copyErr}
	}
	go relay(true, spoofed, client)
	go relay(false, client, server)

	var first, second copied
	stopped := false
	select {
	case first = <-done:
	case <-s.ctx.Done():
		stopped = true
	}
	_ = client.Close()
	_ = server.Close()
	if stopped {
		first = <-done
	}
	second = <-done
	_ = spoofed.Close()

	sent, received := first.bytes, second.bytes
	if !first.up {
		sent, received = received, sent
	}
	severity, reason := xlog.Severity_Info, "closed"
	switch {
	case stopped || s.ctx.Err() != nil:
		reason = "stopped"
	case sent > 0 && received == 0:
		severity, reason = xlog.Severity_Warning, "no reply from Worker endpoint"
		if first.err != nil {
			reason += ": " + first.err.Error()
		}
	case first.err != nil:
		reason = first.err.Error()
	}
	logf(severity, "#%d %s (sent %d, received %d bytes, %s)", id, reason, sent, received, time.Since(started).Round(100*time.Millisecond))
}

func logf(severity xlog.Severity, format string, args ...any) {
	xlog.Record(&xlog.GeneralMessage{Severity: severity, Content: "[WORKER SNI SPOOF] " + fmt.Sprintf(format, args...)})
}

func (s *Server) Stop() {
	if s == nil {
		return
	}
	s.cancel()
	_ = s.listener.Close()
	s.connMu.Lock()
	active := make([]net.Conn, 0, len(s.conns))
	for conn := range s.conns {
		active = append(active, conn)
	}
	s.connMu.Unlock()
	for _, conn := range active {
		_ = conn.Close()
	}
	s.wg.Wait()
}
