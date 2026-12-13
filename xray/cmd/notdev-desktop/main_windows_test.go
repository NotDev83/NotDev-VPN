//go:build windows

package main

import (
	"encoding/json"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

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

func TestAetherStartRequestDecodesFlutterJSONFields(t *testing.T) {
	raw := `{"command":"start","aetherConfigDir":"C:\\Users\\test\\AppData\\Local\\NotDev\\aether","aetherProtocol":"gool","aetherEnvironment":{"AETHER_NAT64":"NL","AETHER_GOOL_INNER":"203.0.113.8:2408","AETHER_MASQUE_HTTP2":"1","AETHER_MASQUE_SNI":"example.com","AETHER_PEER":"masque.example:443"},"verifyConnection":true}`
	var req request
	if err := json.Unmarshal([]byte(raw), &req); err != nil {
		t.Fatal(err)
	}
	if req.AetherProtocol != "gool" {
		t.Fatalf("AetherProtocol = %q, want gool", req.AetherProtocol)
	}
	if req.AetherConfigDir == "" {
		t.Fatal("AetherConfigDir was not decoded")
	}
	for key, want := range map[string]string{
		"AETHER_NAT64": "NL",
		"AETHER_GOOL_INNER": "203.0.113.8:2408",
		"AETHER_MASQUE_HTTP2": "1",
		"AETHER_MASQUE_SNI": "example.com",
		"AETHER_PEER": "masque.example:443",
	} {
		if got := req.AetherEnvironment[key]; got != want {
			t.Errorf("AetherEnvironment[%q] = %q, want %q", key, got, want)
		}
	}
	if !req.VerifyConnection {
		t.Fatal("GOOL request must verify the connection before reporting connected")
	}
}

func TestAetherProtocolFlag(t *testing.T) {
	for protocol, want := range map[string]string{
		"gool": "--gool",
		"masque": "--masque",
		"wg": "--wg",
	} {
		if got := aetherProtocolFlag(protocol); got != want {
			t.Errorf("aetherProtocolFlag(%q) = %q, want %q", protocol, got, want)
		}
	}
}

func TestAetherEnvironmentKeepsGOOLAndMASQUESettingsOnly(t *testing.T) {
	got := aetherEnvironment(
		[]string{"PATH=C:\\Windows", "AETHER_NAT64=stale", "AETHER_UNRELATED=stale", "RUST_LOG=debug"},
		"C:\\NotDev\\aether",
		map[string]string{
			"AETHER_NAT64": "NL",
			"AETHER_GOOL_INNER": "203.0.113.8:2408",
			"AETHER_MASQUE_HTTP2": "1",
			"AETHER_MASQUE_SNI": "example.com",
			"AETHER_PEER": "masque.example:443",
			"AETHER_WG_PEER": "must-not-be-used",
			"AETHER_UNRELATED": "must-not-pass",
		},
	)
	values := map[string]string{}
	for _, entry := range got {
		key, value, ok := strings.Cut(entry, "=")
		if ok {
			values[key] = value
		}
	}
	for key, want := range map[string]string{
		"AETHER_NAT64": "NL",
		"AETHER_GOOL_INNER": "203.0.113.8:2408",
		"AETHER_MASQUE_HTTP2": "1",
		"AETHER_MASQUE_SNI": "example.com",
		"AETHER_PEER": "masque.example:443",
		"AETHER_CONFIG": filepath.Join("C:\\NotDev\\aether", "aether.toml"),
		"AETHER_MASQUE_CONFIG": filepath.Join("C:\\NotDev\\aether", "aether-masque.toml"),
	} {
		if values[key] != want {
			t.Errorf("%s = %q, want %q", key, values[key], want)
		}
	}
	if _, ok := values["AETHER_WG_PEER"]; ok {
		t.Error("GOOL must use the MASQUE peer, not the standalone WireGuard peer")
	}
	if _, ok := values["AETHER_UNRELATED"]; ok {
		t.Error("unapproved AETHER environment variable was passed through")
	}
	if _, ok := values["RUST_LOG"]; ok {
		t.Error("inherited RUST_LOG must be removed")
	}
	if values["PATH"] != "C:\\Windows" {
		t.Error("ordinary inherited environment variables must be preserved")
	}
}

func TestAetherGOOLIdentityFilesUseMASQUEOuterAndDedicatedInnerIdentity(t *testing.T) {
	got := aetherIdentityFiles("gool")
	want := []aetherIdentityFile{
		{name: "masque", file: "aether-masque.toml"},
		{name: "gool", file: "aether-masque-gool.toml"},
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("GOOL identity files = %#v, want %#v", got, want)
	}
}

