//go:build windows

package internet

import "golang.org/x/sys/windows"

func sendOOB(fd uintptr, data []byte) (int, error) {
	if len(data) == 0 {
		return 0, nil
	}
	buf := windows.WSABuf{Len: uint32(len(data)), Buf: &data[0]}
	var sent uint32
	err := windows.WSASend(windows.Handle(fd), &buf, 1, &sent, windows.MSG_OOB, nil, nil)
	return int(sent), err
}
