//go:build linux

package xray

import (
	"context"
	"errors"
	"fmt"
	"net"
	"os"
	"strconv"
	"strings"
)

// defaultScannerPhysicalInterface picks the interface of the lowest-metric
// IPv4 default route from /proc/net/route, skipping tunnel/virtual
// interfaces so V2Ray probes leave through the physical link even while
// the app tunnel is up (the Linux counterpart of the Windows adapter
// selection; previously this was a stub that always failed on Linux).
func defaultScannerPhysicalInterface() (scannerPhysicalInterface, error) {
	data, err := os.ReadFile("/proc/net/route")
	if err != nil {
		return scannerPhysicalInterface{}, fmt.Errorf("read Linux routes: %w", err)
	}
	name, err := parseLinuxDefaultRouteInterface(string(data))
	if err != nil {
		return scannerPhysicalInterface{}, err
	}
	iface, err := net.InterfaceByName(name)
	if err != nil {
		return scannerPhysicalInterface{}, fmt.Errorf("resolve physical interface %q: %w", name, err)
	}
	return scannerPhysicalInterface{Name: iface.Name, Index: iface.Index, IPv4Index: iface.Index}, nil
}

func isLinuxTunnelInterface(name string) bool {
	for _, prefix := range []string{"tun", "tap", "wg", "xray", "utun", "ppp", "docker", "veth", "virbr", "br-"} {
		if strings.HasPrefix(name, prefix) {
			return true
		}
	}
	return false
}

// parseLinuxDefaultRouteInterface returns the interface of the
// lowest-metric default route (destination 00000000) that is up and not
// a tunnel/virtual interface. /proc/net/route columns:
// Iface Destination Gateway Flags RefCnt Use Metric Mask ...
func parseLinuxDefaultRouteInterface(content string) (string, error) {
	best := ""
	bestMetric := -1
	for _, line := range strings.Split(content, "\n")[1:] {
		fields := strings.Fields(line)
		if len(fields) < 8 || fields[1] != "00000000" || fields[7] != "00000000" {
			continue
		}
		flags, err := strconv.ParseUint(fields[3], 16, 32)
		if err != nil || flags&0x1 == 0 { // RTF_UP
			continue
		}
		if isLinuxTunnelInterface(fields[0]) {
			continue
		}
		metric, err := strconv.Atoi(fields[6])
		if err != nil {
			continue
		}
		if bestMetric < 0 || metric < bestMetric {
			best, bestMetric = fields[0], metric
		}
	}
	if best == "" {
		return "", errors.New("no physical interface has a default route outside the app tunnel")
	}
	return best, nil
}

// resolveScannerAddress resolves with the system resolver. The probe
// outbound itself is bound to the physical interface
// (setScannerPhysicalInterface), so the measured connection leaves
// directly even if the name came from the local resolver cache.
func resolveScannerAddress(ctx context.Context, host string, physical scannerPhysicalInterface) (string, error) {
	if ip := net.ParseIP(host); ip != nil {
		return ip.String(), nil
	}
	addresses, err := net.DefaultResolver.LookupIPAddr(ctx, host)
	if err != nil {
		return "", err
	}
	for _, address := range addresses {
		if address.IP != nil && address.IP.To4() != nil &&
			!address.IP.IsUnspecified() && !address.IP.IsMulticast() {
			return address.IP.String(), nil
		}
	}
	for _, address := range addresses {
		if address.IP != nil && address.IP.To4() == nil &&
			!address.IP.IsUnspecified() && !address.IP.IsMulticast() {
			return address.IP.String(), nil
		}
	}
	return "", fmt.Errorf("DNS returned no usable address for %q", host)
}
