//go:build windows

package internet

import (
	"context"
	"os"
	"sync/atomic"
	"syscall"
	"time"

	"github.com/xtls/xray-core/common/errors"
	"github.com/xtls/xray-core/common/net"
)

// Windows implementation adapted from Patterniha/Xray-core (MPL-2.0).
type dialModeConn struct {
	net.Conn
	oob           []dialStep
	ttl           []dialStep
	ipv6          bool
	idx           int
	n             int
	defTTL        int
	sent          uint64
	urgentSent    bool
	writeDeadline atomic.Int64
}

func newDialModeConn(conn net.Conn, oob, ttl []dialStep, ipv6 bool) net.Conn {
	return &dialModeConn{Conn: conn, oob: oob, ttl: ttl, ipv6: ipv6, n: max(len(oob), len(ttl)), defTTL: -1}
}

func (c *dialModeConn) Write(p []byte) (int, error) {
	if c.idx >= c.n {
		return c.Conn.Write(p)
	}
	i := c.idx
	c.idx++
	var urgent bool
	var oobByte byte
	if i < len(c.oob) {
		urgent, oobByte = true, c.oob[i].v
	}
	var setTTL bool
	var ttl byte
	if i < len(c.ttl) {
		setTTL, ttl = true, c.ttl[i].v
	}
	if !urgent && !setTTL {
		n, err := c.Conn.Write(p)
		c.sent += uint64(n)
		return n, err
	}
	var raw syscall.RawConn
	if sc, ok := c.Conn.(syscall.Conn); ok {
		raw, _ = sc.SyscallConn()
	}
	if raw == nil {
		if setTTL {
			return 0, errors.New("dialMode ttl: the connection has no socket")
		}
		return c.Conn.Write(p)
	}
	if urgent && c.urgentSent {
		if err := c.waitAcked(raw); err != nil {
			c.idx = i
			return 0, err
		}
	}
	if setTTL {
		if c.defTTL < 0 {
			def, err := getSocketTTL(raw, c.ipv6)
			if err != nil {
				return 0, errors.New("dialMode ttl: failed to read the TTL").Base(err)
			}
			c.defTTL = def
		}
		if err := setSocketTTL(raw, c.ipv6, int(ttl)); err != nil {
			return 0, errors.New("dialMode ttl: failed to set the TTL").Base(err)
		}
	}
	var n int
	var err error
	if urgent {
		n, err = c.writeOOB(raw, p, oobByte)
	} else {
		n, err = c.Conn.Write(p)
		c.sent += uint64(n)
	}
	if setTTL {
		if !waitSent(raw, c.sent) {
			errors.LogWarning(context.Background(), "dialMode ttl: data not sent yet 1ms after the write, restoring the default TTL anyway")
		}
		if restoreErr := setSocketTTL(raw, c.ipv6, c.defTTL); restoreErr != nil && err == nil {
			err = errors.New("dialMode ttl: failed to restore the TTL").Base(restoreErr)
		}
	}
	return n, err
}

func (c *dialModeConn) writeOOB(raw syscall.RawConn, p []byte, oobByte byte) (int, error) {
	data := make([]byte, len(p)+1)
	copy(data, p)
	data[len(p)] = oobByte
	var sent int
	var sendErr error
	ctrlErr := raw.Write(func(fd uintptr) bool {
		n, err := sendOOB(fd, data)
		if err == syscall.EAGAIN || err == syscall.EWOULDBLOCK {
			return false
		}
		sent, sendErr = n, err
		return true
	})
	if ctrlErr != nil {
		return 0, ctrlErr
	}
	if sendErr != nil {
		return 0, sendErr
	}
	c.sent += uint64(sent)
	c.urgentSent = true
	if sent < len(data) {
		return min(sent, len(p)), errors.New("dialMode oob: short urgent send, ", sent, " of ", len(data), " bytes")
	}
	return len(p), nil
}

func (c *dialModeConn) waitAcked(raw syscall.RawConn) error {
	const interval, limit = 30 * time.Millisecond, 5 * time.Second
	end := time.Now().Add(limit)
	for {
		acked, err := allAcked(raw, c.sent)
		if err != nil || acked {
			return err
		}
		now := time.Now()
		sleep := min(interval, end.Sub(now))
		if deadline := c.writeDeadline.Load(); deadline != 0 {
			if now.UnixNano() >= deadline {
				return os.ErrDeadlineExceeded
			}
			sleep = min(sleep, time.Duration(deadline-now.UnixNano()))
		}
		if sleep <= 0 {
			return errors.New("dialMode oob: no acknowledgment from the peer in ", limit)
		}
		time.Sleep(sleep)
	}
}

func (c *dialModeConn) SetDeadline(t time.Time) error {
	c.storeWriteDeadline(t)
	return c.Conn.SetDeadline(t)
}
func (c *dialModeConn) SetWriteDeadline(t time.Time) error {
	c.storeWriteDeadline(t)
	return c.Conn.SetWriteDeadline(t)
}
func (c *dialModeConn) storeWriteDeadline(t time.Time) {
	var deadline int64
	if !t.IsZero() {
		deadline = t.UnixNano()
	}
	c.writeDeadline.Store(deadline)
}
func (c *dialModeConn) SyscallConn() (syscall.RawConn, error) {
	if sc, ok := c.Conn.(syscall.Conn); ok {
		return sc.SyscallConn()
	}
	return nil, errors.New("dialModeConn: underlying connection is not a syscall.Conn")
}
