//go:build windows

package main

import "testing"

func TestSystemProxyAddressFromConfigUsesMixedInboundPort(t *testing.T) {
	address, err := systemProxyAddressFromConfig(`{"inbounds":[{"tag":"tun-in","port":0},{"tag":"mixed-in","port":10990} ]}`)
	if err != nil {
		t.Fatal(err)
	}
	if want := "127.0.0.1:10990"; address != want {
		t.Fatalf("system proxy address = %q, want %q", address, want)
	}
}

func TestSystemProxyAddressFromConfigRequiresMixedInbound(t *testing.T) {
	if _, err := systemProxyAddressFromConfig(`{"inbounds":[{"tag":"tun-in","port":0}]}`); err == nil {
		t.Fatal("expected an error when the mixed-in inbound is missing")
	}
}

func TestSystemProxyAddressFromConfigRejectsInvalidJSON(t *testing.T) {
	if _, err := systemProxyAddressFromConfig(`{"inbounds":`); err == nil {
		t.Fatal("expected an error for invalid Xray JSON")
	}
}
