package internet

import (
	"runtime"
	"strings"

	"github.com/xtls/xray-core/common/errors"
	"github.com/xtls/xray-core/common/net"
)

// Patterniha's Xray dialMode presets used by NotDev. The internal CustomSockopt marker
// carries this value through Xray's existing protobuf SocketConfig without changing its schema.
const (
	notDevDialModeSystem  = "notdev-internal"
	notDevDialModeNetwork = "dialmode"
)

type dialStep struct {
	v byte
}

type dialModeOptions struct {
	oob []dialStep
	ttl []dialStep
}

func parseNotDevDialMode(value string) (*dialModeOptions, error) {
	switch strings.TrimSpace(value) {
	case "", "default":
		return nil, nil
	case "oob.0":
		return &dialModeOptions{oob: []dialStep{{v: 0}}}, nil
	case "oob.0,0":
		return &dialModeOptions{oob: []dialStep{{v: 0}, {v: 0}}}, nil
	case "ttl.10":
		return &dialModeOptions{ttl: []dialStep{{v: 10}}}, nil
	default:
		if strings.HasPrefix(value, "Decoy222.") {
			return nil, errors.New("Decoy222 dialMode is not supported on Windows; Patterniha limits it to Linux and Android")
		}
		return nil, errors.New("unsupported NotDev dialMode preset: ", value)
	}
}

// ValidateNotDevDialMode rejects unsupported values while the Xray config is being built.
func ValidateNotDevDialMode(value string) error {
	options, err := parseNotDevDialMode(value)
	if err != nil {
		return err
	}
	if options != nil && runtime.GOOS != "windows" {
		return errors.New("NotDev dialMode presets are currently implemented only for Windows")
	}
	return nil
}

func notDevDialModeFromSocketConfig(config *SocketConfig) string {
	if config == nil {
		return ""
	}
	for _, option := range config.CustomSockopt {
		if option != nil && option.System == notDevDialModeSystem && option.Network == notDevDialModeNetwork {
			return option.Value
		}
	}
	return ""
}

func addrIsIPv6(addr net.Addr) bool {
	var ip net.IP
	switch value := addr.(type) {
	case *net.TCPAddr:
		ip = value.IP
	case *net.UDPAddr:
		ip = value.IP
	case *net.IPAddr:
		ip = value.IP
	default:
		if addr == nil {
			return false
		}
		host, _, err := net.SplitHostPort(addr.String())
		if err != nil {
			host = addr.String()
		}
		ip = net.ParseIP(host)
	}
	return ip != nil && ip.To4() == nil
}
