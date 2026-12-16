//go:build windows

package internet

import (
	"syscall"
	"time"

	"golang.org/x/sys/windows"
)

func ttlSockopt(ipv6 bool) (level, option int) {
	if ipv6 {
		return windows.IPPROTO_IPV6, windows.IPV6_UNICAST_HOPS
	}
	return windows.IPPROTO_IP, windows.IP_TTL
}

func getSocketTTL(raw syscall.RawConn, ipv6 bool) (int, error) {
	level, option := ttlSockopt(ipv6)
	var ttl int
	var err error
	if controlErr := raw.Control(func(fd uintptr) {
		ttl, err = windows.GetsockoptInt(windows.Handle(fd), level, option)
	}); controlErr != nil {
		return 0, controlErr
	}
	return ttl, err
}

func setSocketTTL(raw syscall.RawConn, ipv6 bool, ttl int) error {
	level, option := ttlSockopt(ipv6)
	var err error
	if controlErr := raw.Control(func(fd uintptr) {
		err = windows.SetsockoptInt(windows.Handle(fd), level, option, ttl)
	}); controlErr != nil {
		return controlErr
	}
	return err
}

func waitSent(raw syscall.RawConn, sent uint64) bool {
	time.Sleep(time.Millisecond)
	info, err := getTCPInfo(raw)
	if err != nil || info == nil {
		return true
	}
	return info.BytesOut >= sent+uint64(info.BytesRetrans)
}
