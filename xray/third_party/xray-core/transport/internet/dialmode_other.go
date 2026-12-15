//go:build !windows

package internet

import "github.com/xtls/xray-core/common/net"

// Windows is the supported NotDev desktop target for the dialMode presets. Other targets
// retain the normal Xray dialer until their platform-specific socket implementation is added.
func newDialModeConn(conn net.Conn, _, _ []dialStep, _ bool) net.Conn {
	return conn
}
