//go:build windows

package internet

import (
	"syscall"
	"unsafe"

	"golang.org/x/sys/windows"
)

const sioTCPInfo = 0xD8000027
const (
	tcpStateEstablished = 4
	tcpStateCloseWait = 7
)

type tcpInfoV0 struct {
	State uint32
	Mss uint32
	ConnectionTimeMs uint64
	TimestampsEnabled bool
	RttUs uint32
	MinRttUs uint32
	BytesInFlight uint32
	Cwnd uint32
	SndWnd uint32
	RcvWnd uint32
	RcvBuf uint32
	BytesOut uint64
	BytesIn uint64
	BytesReordered uint32
	BytesRetrans uint32
	FastRetrans uint32
	DupAcksIn uint32
	TimeoutEpisodes uint32
	SynRetrans uint8
}

func getTCPInfo(raw syscall.RawConn) (*tcpInfoV0, error) {
	var info tcpInfoV0
	var err error
	if controlErr := raw.Control(func(fd uintptr) {
		var version uint32
		var returned uint32
		err = windows.WSAIoctl(windows.Handle(fd), sioTCPInfo,
			(*byte)(unsafe.Pointer(&version)), uint32(unsafe.Sizeof(version)),
			(*byte)(unsafe.Pointer(&info)), uint32(unsafe.Sizeof(info)),
			&returned, nil, 0)
	}); controlErr != nil {
		return nil, controlErr
	}
	if err != nil {
		return nil, nil
	}
	return &info, nil
}

func allAcked(raw syscall.RawConn, sent uint64) (bool, error) {
	info, err := getTCPInfo(raw)
	if err != nil || info == nil {
		return true, err
	}
	if info.State != tcpStateEstablished && info.State != tcpStateCloseWait {
		return true, nil
	}
	return info.BytesInFlight == 0 && info.BytesOut >= sent+uint64(info.BytesRetrans), nil
}

func waitSent(raw syscall.RawConn, sent uint64) bool {
	timeSleepOneMillisecond()
	info, err := getTCPInfo(raw)
	if err != nil || info == nil {
		return true
	}
	return info.BytesOut >= sent+uint64(info.BytesRetrans)
}
