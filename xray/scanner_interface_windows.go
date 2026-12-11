//go:build windows

package xray

import (
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"net"
	"net/netip"
	"strings"
	"syscall"
	"unsafe"

	"golang.org/x/sys/windows"
)

const (
	scannerIfTypeEthernet = 6
	scannerIfTypeWiFi     = 71
	scannerIfTypeWWAN     = 243
	scannerIfTypeWWAN2    = 244
	scannerIPUnicastIf    = 31
	scannerIPv6UnicastIf  = 31
)

func isScannerPhysicalInterfaceType(typ uint32) bool {
	switch typ {
	case scannerIfTypeEthernet, scannerIfTypeWiFi, scannerIfTypeWWAN, scannerIfTypeWWAN2:
		return true
	default:
		return false
	}
}

// defaultScannerPhysicalInterface selects the lowest-metric default route
// on an active hardware network adapter. VPN, tunnel and loopback adapters
// are deliberately excluded even when their routes have a lower metric.
func defaultScannerPhysicalInterface() (scannerPhysicalInterface, error) {
	var table *windows.MibIpForwardTable2
	if err := windows.GetIpForwardTable2(windows.AF_UNSPEC, &table); err != nil {
		return scannerPhysicalInterface{}, fmt.Errorf("read Windows default routes: %w", err)
	}
	if table == nil {
		return scannerPhysicalInterface{}, errors.New("Windows returned an empty route table")
	}
	defer windows.FreeMibTable(unsafe.Pointer(table))

	bestIndex := uint32(0)
	bestFamily := uint16(windows.AF_INET)
	bestMetric := ^uint64(0)
	for _, route := range table.Rows() {
		family := route.DestinationPrefix.Prefix.Family
		if route.DestinationPrefix.PrefixLength != 0 || (family != windows.AF_INET && family != windows.AF_INET6) {
			continue
		}

		ipRow := windows.MibIpInterfaceRow{Family: family, InterfaceIndex: route.InterfaceIndex}
		if err := windows.GetIpInterfaceEntry(&ipRow); err != nil || ipRow.Connected == 0 || ipRow.DisableDefaultRoutes != 0 {
			continue
		}

		ifRow := windows.MibIfRow2{InterfaceLuid: ipRow.InterfaceLuid}
		if err := windows.GetIfEntry2Ex(windows.MibIfEntryNormal, &ifRow); err != nil ||
			ifRow.OperStatus != windows.IfOperStatusUp ||
			ifRow.InterfaceAndOperStatusFlags&1 == 0 ||
			!isScannerPhysicalInterfaceType(ifRow.Type) {
			continue
		}

		metric := uint64(route.Metric) + uint64(ipRow.Metric)
		if metric < bestMetric {
			bestIndex, bestFamily, bestMetric = route.InterfaceIndex, family, metric
		}
	}
	if bestIndex == 0 {
		return scannerPhysicalInterface{}, errors.New("no active physical adapter has a default route outside the app tunnel")
	}
	return scannerPhysicalInterfaceForRoute(bestFamily, bestIndex)
}

func scannerPhysicalInterfaceForRoute(family uint16, index uint32) (scannerPhysicalInterface, error) {
	ipRow := windows.MibIpInterfaceRow{Family: family, InterfaceIndex: index}
	if err := windows.GetIpInterfaceEntry(&ipRow); err != nil {
		return scannerPhysicalInterface{}, fmt.Errorf("resolve physical route interface: %w", err)
	}
	ifRow := windows.MibIfRow2{InterfaceLuid: ipRow.InterfaceLuid}
	if err := windows.GetIfEntry2Ex(windows.MibIfEntryNormal, &ifRow); err != nil {
		return scannerPhysicalInterface{}, fmt.Errorf("resolve physical adapter details: %w", err)
	}

	ipv4 := windows.MibIpInterfaceRow{Family: windows.AF_INET, InterfaceLuid: ifRow.InterfaceLuid}
	ipv4Index := 0
	if windows.GetIpInterfaceEntry(&ipv4) == nil {
		ipv4Index = int(ipv4.InterfaceIndex)
	}
	ipv6 := windows.MibIpInterfaceRow{Family: windows.AF_INET6, InterfaceLuid: ifRow.InterfaceLuid}
	ipv6Index := 0
	if windows.GetIpInterfaceEntry(&ipv6) == nil {
		ipv6Index = int(ipv6.InterfaceIndex)
	}
	goIndex := ipv4Index
	if goIndex == 0 {
		goIndex = ipv6Index
	}
	if goIndex <= 0 {
		return scannerPhysicalInterface{}, errors.New("physical adapter has no usable interface index")
	}
	iface, err := net.InterfaceByIndex(goIndex)
	if err != nil {
		return scannerPhysicalInterface{}, fmt.Errorf("resolve physical adapter %d: %w", goIndex, err)
	}
	if iface.Name == "" {
		return scannerPhysicalInterface{}, errors.New("Windows returned an unnamed physical adapter")
	}
	return scannerPhysicalInterface{
		Name: iface.Name, Index: goIndex, IPv4Index: ipv4Index, IPv6Index: ipv6Index,
		IPv6: family == windows.AF_INET6,
	}, nil
}

type scannerDNSServer struct {
	Address       string
	InterfaceIndex int
}

func scannerPhysicalDNSServers(physical scannerPhysicalInterface) ([]scannerDNSServer, error) {
	const flags = windows.GAA_FLAG_SKIP_ANYCAST | windows.GAA_FLAG_SKIP_MULTICAST | windows.GAA_FLAG_SKIP_FRIENDLY_NAME
	size := uint32(16 << 10)
	for range 3 {
		buffer := make([]byte, size)
		first := (*windows.IpAdapterAddresses)(unsafe.Pointer(&buffer[0]))
		err := windows.GetAdaptersAddresses(windows.AF_UNSPEC, flags, 0, first, &size)
		if errors.Is(err, windows.ERROR_BUFFER_OVERFLOW) {
			continue
		}
		if err != nil {
			return nil, fmt.Errorf("read physical adapter DNS servers: %w", err)
		}

		var servers []scannerDNSServer
		for adapter := first; adapter != nil; adapter = adapter.Next {
			if adapter.IfIndex != uint32(physical.IPv4Index) && adapter.Ipv6IfIndex != uint32(physical.IPv6Index) {
				continue
			}
			for dns := adapter.FirstDnsServerAddress; dns != nil; dns = dns.Next {
				ip, ok := netip.AddrFromSlice(dns.Address.IP())
				if !ok {
					continue
				}
				ip = ip.Unmap()
				if !ip.IsValid() || ip.IsUnspecified() || ip.IsLoopback() || ip.IsMulticast() || ip.IsLinkLocalUnicast() {
					continue
				}
				interfaceIndex := physical.IPv4Index
				if ip.Is6() {
					interfaceIndex = physical.IPv6Index
				}
				if interfaceIndex == 0 {
					continue
				}
				servers = append(servers, scannerDNSServer{
					Address: net.JoinHostPort(ip.String(), "53"), InterfaceIndex: interfaceIndex,
				})
			}
		}
		if len(servers) == 0 {
			return nil, errors.New("the physical adapter has no usable DNS server")
		}
		return servers, nil
	}
	return nil, windows.ERROR_BUFFER_OVERFLOW
}

func bindScannerSocket(c syscall.RawConn, address string, index int) error {
	host, _, err := net.SplitHostPort(address)
	if err != nil {
		return fmt.Errorf("parse physical DNS server address: %w", err)
	}
	ip := net.ParseIP(host)
	if ip == nil {
		return fmt.Errorf("physical DNS server %q is not an IP address", host)
	}
	var socketErr error
	err = c.Control(func(fd uintptr) {
		if ip.To4() != nil {
			var bytes [4]byte
			binary.BigEndian.PutUint32(bytes[:], uint32(index))
			ifIndex := int(binary.NativeEndian.Uint32(bytes[:]))
			socketErr = windows.SetsockoptInt(windows.Handle(fd), windows.IPPROTO_IP, scannerIPUnicastIf, ifIndex)
		} else {
			socketErr = windows.SetsockoptInt(windows.Handle(fd), windows.IPPROTO_IPV6, scannerIPv6UnicastIf, index)
		}
	})
	if err != nil {
		return err
	}
	return socketErr
}

// resolveScannerAddress asks only the selected physical adapter's DNS
// servers, and binds those DNS sockets to that same adapter.
func resolveScannerAddress(ctx context.Context, host string, physical scannerPhysicalInterface) (string, error) {
	if ip := net.ParseIP(host); ip != nil {
		return ip.String(), nil
	}
	servers, err := scannerPhysicalDNSServers(physical)
	if err != nil {
		return "", err
	}
	resolver := &net.Resolver{
		PreferGo: true,
		Dial: func(ctx context.Context, network, _ string) (net.Conn, error) {
			var lastErr error
			for _, server := range servers {
				dialer := net.Dialer{
					Control: func(_ string, address string, raw syscall.RawConn) error {
						return bindScannerSocket(raw, address, server.InterfaceIndex)
					},
				}
				conn, err := dialer.DialContext(ctx, network, server.Address)
				if err == nil {
					return conn, nil
				}
				lastErr = err
			}
			if lastErr == nil {
				lastErr = errors.New("no physical DNS server available")
			}
			return nil, lastErr
		},
	}
	addresses, err := resolver.LookupIPAddr(ctx, host)
	if err != nil {
		return "", err
	}
	// Prefer the address family of the physical adapter's best default
	// route, then fall back to the other family if the DNS answer lacks it.
	if physical.IPv6 {
		for _, address := range addresses {
			if address.IP != nil && address.IP.To4() == nil &&
				!address.IP.IsUnspecified() && !address.IP.IsMulticast() {
				return address.IP.String(), nil
			}
		}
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
	return "", fmt.Errorf("physical DNS returned no usable address for %q", host)
}
