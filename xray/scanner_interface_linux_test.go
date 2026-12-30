//go:build linux

package xray

import "testing"

func TestParseLinuxDefaultRouteInterfaceSkipsTunnel(t *testing.T) {
	content := "Iface\tDestination\tGateway\tFlags\tRefCnt\tUse\tMetric\tMask\tMTU\tWindow\tIRTT\n" +
		"xray0\t00000000\t010012AC\t0003\t0\t0\t0\t00000000\t0\t0\t0\n" +
		"wlp2s0\t00000000\t0101A8C0\t0003\t0\t0\t600\t00000000\t0\t0\t0\n" +
		"eth0\t00000000\t0101A8C0\t0003\t0\t0\t100\t00000000\t0\t0\t0\n" +
		"eth0\t0001A8C0\t00000000\t0001\t0\t0\t100\t00FFFFFF\t0\t0\t0\n"
	name, err := parseLinuxDefaultRouteInterface(content)
	if err != nil {
		t.Fatal(err)
	}
	if name != "eth0" {
		t.Fatalf("interface = %q, want eth0 (lowest metric physical)", name)
	}
}

func TestParseLinuxDefaultRouteInterfaceNone(t *testing.T) {
	content := "Iface\tDestination\tGateway\tFlags\tRefCnt\tUse\tMetric\tMask\n" +
		"tun0\t00000000\t00000000\t0003\t0\t0\t0\t00000000\n"
	if _, err := parseLinuxDefaultRouteInterface(content); err == nil {
		t.Fatal("expected error when only a tunnel default route exists")
	}
}
