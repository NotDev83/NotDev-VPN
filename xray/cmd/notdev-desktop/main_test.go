//go:build windows || linux || darwin

package main

import (
	"encoding/json"
	"errors"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"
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
	raw := `{"command":"start","aetherConfigDir":"C:\\Users\\test\\AppData\\Local\\NotDev\\aether","aetherProtocol":"gool","aetherEnvironment":{"AETHER_NAT64":"NL","AETHER_GOOL_INNER":"203.0.113.8:2408","AETHER_MASQUE_HTTP2":"0","AETHER_MASQUE_SNI":"example.com","AETHER_OPENER":"stun","AETHER_ECH":"auto","AETHER_ECH_DNS":"udp://1.1.1.1","AETHER_ECH_DOMAIN":"cloudflare-ech.com","AETHER_PEER":"masque.example:443"},"verifyConnection":true}`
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
		"AETHER_NAT64":        "NL",
		"AETHER_GOOL_INNER":   "203.0.113.8:2408",
		"AETHER_MASQUE_HTTP2": "0",
		"AETHER_MASQUE_SNI":   "example.com",
		"AETHER_OPENER":       "stun",
		"AETHER_ECH":          "auto",
		"AETHER_ECH_DNS":      "udp://1.1.1.1",
		"AETHER_ECH_DOMAIN":   "cloudflare-ech.com",
		"AETHER_PEER":         "masque.example:443",
	} {
		if got := req.AetherEnvironment[key]; got != want {
			t.Errorf("AetherEnvironment[%q] = %q, want %q", key, got, want)
		}
	}
	if !req.VerifyConnection {
		t.Fatal("GOOL request must verify the connection before reporting connected")
	}
}

func TestNormalizeAetherScanModeMatchesPattN(t *testing.T) {
	for _, tc := range []struct{ input, want string }{
		{"", "balanced"},
		{"balanced", "balanced"},
		{"stealth", "verified"},
		{"verified", "verified"},
		{"ironclad", "ironclad"},
	} {
		if got := normalizeAetherScanMode(tc.input); got != tc.want {
			t.Errorf("normalizeAetherScanMode(%q) = %q, want %q", tc.input, got, tc.want)
		}
	}
}

func TestAetherScanArgumentsMirrorPattNProfileSettings(t *testing.T) {
	args := aetherScanArguments("masque", "127.0.0.1:0", "socks5://127.0.0.1:10833", map[string]string{
		"AETHER_SCAN":                     "stealth",
		"AETHER_IP":                       "4",
		"AETHER_DNS":                      "8.8.8.8",
		"AETHER_NOIZE":                    "firewall",
		"AETHER_MASQUE_HTTP2":             "1",
		"AETHER_MASQUE_SNI":               "chatgpt.com",
		"AETHER_MASQUE_H2_FRAGMENT":       "1",
		"AETHER_MASQUE_H2_FRAGMENT_SIZE":  "8-16",
		"AETHER_MASQUE_H2_FRAGMENT_DELAY": "2-10",
		"AETHER_ECH":                      "auto",
		"AETHER_ECH_DNS":                  "udp://8.8.8.8",
		"AETHER_ECH_DOMAIN":               "cloudflare-ech.com",
		"AETHER_EXIT_LOC":                 "DE",
		"AETHER_HANDSHAKE_VIA":            "NL",
	})
	for _, want := range []string{"--protocol", "masque", "--scan", "verified", "--ip", "4", "--dns", "8.8.8.8", "--h2", "--fragment", "--fragment-size", "8-16", "--fragment-delay", "2-10", "--masque-sni", "chatgpt.com", "--ech", "auto", "--ech-dns", "udp://8.8.8.8", "--ech-domain", "cloudflare-ech.com", "--exit-loc", "DE", "--handshake-via", "NL", "--upstream", "socks5://127.0.0.1:10833"} {
		found := false
		for _, arg := range args {
			if arg == want {
				found = true
				break
			}
		}
		if !found {
			t.Errorf("Aether scan arguments do not contain %q: %#v", want, args)
		}
	}
	for _, forbidden := range []string{"--peer", "--wg-peer", "--noize"} {
		for _, arg := range args {
			if arg == forbidden {
				t.Errorf("H2 MASQUE scan must not pin a peer or pass noize with %q", forbidden)
			}
		}
	}
}

func TestAetherTlsFingerprintArgumentsMirrorPattNProfiles(t *testing.T) {
	cases := []struct {
		profile string
		want    []string
	}{
		{"", []string{"--tls-groups", "X25519MLKEM768:X25519:P-256:P-384", "--tls-alps", "new", "--tls-server-padding", "6000", "--enable-grease-sigalgs", "--enable-ech-grease"}},
		{"chrome", []string{"--tls-groups", "X25519MLKEM768:X25519:P-256:P-384", "--tls-alps", "new", "--tls-server-padding", "6000", "--enable-grease-sigalgs", "--enable-ech-grease"}},
		{"chrome-120", []string{"--tls-groups", "X25519:P-256:P-384", "--tls-alps", "old", "--enable-ech-grease"}},
		{"firefox", []string{"--tls13-ciphers", "TLS_AES_128_GCM_SHA256:TLS_CHACHA20_POLY1305_SHA256:TLS_AES_256_GCM_SHA384", "--tls-key-shares", "X25519MLKEM768:X25519:P-256", "--tls-cert-compression", "zlib:brotli:zstd", "--disable-grease", "--disable-session-ticket", "--disable-extension-permutation", "--enable-ech-grease"}},
		{"semi-python", []string{"--tls13-ciphers", "TLS_AES_256_GCM_SHA384:TLS_CHACHA20_POLY1305_SHA256:TLS_AES_128_GCM_SHA256", "--disable-grease", "--disable-ocsp-stapling", "--disable-sct", "--disable-extension-permutation"}},
		{"go", []string{"--tls-groups", "X25519MLKEM768:X25519:P-256:P-384:P-521", "--disable-grease", "--disable-session-ticket", "--disable-extension-permutation"}},
	}
	for _, tc := range cases {
		args := aetherTlsFingerprintArguments(map[string]string{"AETHER_TLS_FINGERPRINT": tc.profile})
		for _, want := range tc.want {
			found := false
			for _, arg := range args {
				if arg == want {
					found = true
					break
				}
			}
			if !found {
				t.Errorf("profile %q arguments do not contain %q: %#v", tc.profile, want, args)
			}
		}
	}
}

func TestAetherProtocolFlag(t *testing.T) {
	for protocol, want := range map[string]string{
		"gool":   "--gool",
		"masque": "--masque",
		"wg":     "--wg",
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
			"AETHER_NAT64":        "NL",
			"AETHER_GOOL_INNER":   "203.0.113.8:2408",
			"AETHER_MASQUE_HTTP2": "1",
			"AETHER_MASQUE_SNI":   "example.com",
			"AETHER_OPENER":       "stun",
			"AETHER_QUIC_V2":      "0", // legacy toggle must no longer pass through
			"AETHER_ECH":          "auto",
			"AETHER_ECH_DNS":      "udp://1.1.1.1",
			"AETHER_ECH_DOMAIN":   "cloudflare-ech.com",
			"AETHER_PEER":         "masque.example:443",
			"AETHER_WG_PEER":      "must-not-be-used",
			"AETHER_UNRELATED":    "must-not-pass",
		},
		"gool",
	)
	values := map[string]string{}
	for _, entry := range got {
		key, value, ok := strings.Cut(entry, "=")
		if ok {
			values[key] = value
		}
	}
	for key, want := range map[string]string{
		"AETHER_NAT64":         "NL",
		"AETHER_GOOL_INNER":    "203.0.113.8:2408",
		"AETHER_MASQUE_HTTP2":  "1",
		"AETHER_MASQUE_SNI":    "example.com",
		"AETHER_ECH":           "auto",
		"AETHER_ECH_DNS":       "udp://1.1.1.1",
		"AETHER_ECH_DOMAIN":    "cloudflare-ech.com",
		"AETHER_PEER":          "masque.example:443",
		"AETHER_CONFIG":        filepath.Join("C:\\NotDev\\aether", "aether.toml"),
		"AETHER_MASQUE_CONFIG": filepath.Join("C:\\NotDev\\aether", "aether-masque.toml"),
	} {
		if values[key] != want {
			t.Errorf("%s = %q, want %q", key, values[key], want)
		}
	}
	if _, ok := values["AETHER_OPENER"]; ok {
		t.Error("AETHER_OPENER must not be passed to Aether when MASQUE HTTP/2 is enabled")
	}
	if _, ok := values["AETHER_WG_PEER"]; ok {
		t.Error("GOOL must use the MASQUE peer, not the standalone WireGuard peer")
	}
	if _, ok := values["AETHER_UNRELATED"]; ok {
		t.Error("unapproved AETHER environment variable was passed through")
	}
	if _, ok := values["AETHER_QUIC_V2"]; ok {
		t.Error("legacy QUIC v2 toggle must not conflict with the new Opener setting")
	}
	if _, ok := values["RUST_LOG"]; ok {
		t.Error("inherited RUST_LOG must be removed")
	}
	if values["PATH"] != "C:\\Windows" {
		t.Error("ordinary inherited environment variables must be preserved")
	}
}

func TestAetherEnvironmentPassesOpenerOnlyForMasqueH3(t *testing.T) {
	cases := []struct {
		name     string
		protocol string
		http2    string
		want     string
	}{
		{name: "MASQUE HTTP/3", protocol: "masque", http2: "0", want: "quic-v2"},
		{name: "GOOL over MASQUE HTTP/3", protocol: "gool", http2: "0", want: "quic-v2"},
		{name: "MASQUE HTTP/2", protocol: "masque", http2: "1"},
		{name: "WireGuard", protocol: "wg", http2: "0"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := aetherEnvironment(nil, t.TempDir(), map[string]string{
				"AETHER_MASQUE_HTTP2": tc.http2,
				"AETHER_OPENER":       "quic-v2",
			}, tc.protocol)
			for _, entry := range got {
				key, value, ok := strings.Cut(entry, "=")
				if ok && key == "AETHER_OPENER" {
					if value != tc.want {
						t.Fatalf("AETHER_OPENER = %q, want %q", value, tc.want)
					}
					return
				}
			}
			if tc.want != "" {
				t.Fatalf("AETHER_OPENER was not passed; want %q", tc.want)
			}
		})
	}
}

func TestAetherEnvironmentKeepsWireGuardPeerForWG(t *testing.T) {
	got := aetherEnvironment(nil, `C:\\NotDev\\aether`, map[string]string{
		"AETHER_PEER":    "wg.example:2408",
		"AETHER_WG_PEER": "wg.example:2408",
	}, "wg")
	values := map[string]string{}
	for _, entry := range got {
		key, value, ok := strings.Cut(entry, "=")
		if ok {
			values[key] = value
		}
	}
	if values["AETHER_WG_PEER"] != "wg.example:2408" {
		t.Fatalf("AETHER_WG_PEER = %q, want wg.example:2408", values["AETHER_WG_PEER"])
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

func TestWaitForAetherReadyReturnsWhenSOCKSProbeSucceeds(t *testing.T) {
	cancel := make(chan struct{})
	done := make(chan struct{})
	ticks := make(chan time.Time, 1)
	ticks <- time.Now()

	probes := 0
	err := waitForAetherReady(cancel, done, ticks, make(chan time.Time), func() bool {
		probes++
		return true
	})
	if err != nil {
		t.Fatalf("waitForAetherReady() error = %v, want nil", err)
	}
	if probes != 1 {
		t.Fatalf("SOCKS probe count = %d, want 1", probes)
	}
}

func TestWaitForAetherReadyReturnsWhenCanceled(t *testing.T) {
	cancel := make(chan struct{})
	close(cancel)

	err := waitForAetherReady(cancel, make(chan struct{}), make(chan time.Time), make(chan time.Time), func() bool {
		t.Fatal("SOCKS probe must not run after cancellation")
		return false
	})
	if !errors.Is(err, errAetherStartCanceled) {
		t.Fatalf("waitForAetherReady() error = %v, want cancellation", err)
	}
}

func TestWaitForAetherReadyReturnsWhenProcessExits(t *testing.T) {
	done := make(chan struct{})
	close(done)

	err := waitForAetherReady(make(chan struct{}), done, make(chan time.Time), make(chan time.Time), nil)
	if !errors.Is(err, errAetherStartExited) {
		t.Fatalf("waitForAetherReady() error = %v, want process-exited", err)
	}
}

func TestWaitForAetherReadyReturnsOnStartupTimeout(t *testing.T) {
	timeout := make(chan time.Time, 1)
	timeout <- time.Now()

	err := waitForAetherReady(make(chan struct{}), make(chan struct{}), make(chan time.Time), timeout, nil)
	if !errors.Is(err, errAetherStartTimeout) {
		t.Fatalf("waitForAetherReady() error = %v, want timeout", err)
	}
}

func TestWaitForAetherReadyRejectsProcessExitDuringSuccessfulProbe(t *testing.T) {
	done := make(chan struct{})
	ticks := make(chan time.Time, 1)
	ticks <- time.Now()

	err := waitForAetherReady(make(chan struct{}), done, ticks, make(chan time.Time), func() bool {
		close(done)
		return true
	})
	if !errors.Is(err, errAetherStartExited) {
		t.Fatalf("waitForAetherReady() error = %v, want process-exited", err)
	}
}

func TestParseAetherSelectedEndpointUsesPattNFinalGatewayLine(t *testing.T) {
	hit, ok := parseAetherSelectedEndpoint("masque", "[+] selected MASQUE gateway 162.159.197.3:443 (rtt 84ms)")
	if !ok {
		t.Fatal("expected PattN-style selected MASQUE gateway to be accepted")
	}
	if hit.Endpoint != "162.159.197.3:443" {
		t.Fatalf("endpoint = %q", hit.Endpoint)
	}
	if hit.PingMs != 84 {
		t.Fatalf("ping = %v, want 84 ms", hit.PingMs)
	}
}

func TestParseAetherSelectedEndpointNormalizesIPv6(t *testing.T) {
	hit, ok := parseAetherSelectedEndpoint("masque", "[+] selected MASQUE gateway 2606:4700:102::3:443 (rtt 90ms)")
	if !ok || hit.Endpoint != "[2606:4700:102::3]:443" {
		t.Fatalf("IPv6 result = %#v, ok=%v", hit, ok)
	}
}

func TestParseAetherSelectedEndpointRejectsIntermediateCandidate(t *testing.T) {
	if hit, ok := parseAetherSelectedEndpoint("masque", "candidate ok 162.159.197.3:443 rtt=84ms"); ok {
		t.Fatalf("intermediate candidate must not be accepted as healthy: %#v", hit)
	}
}

func TestParseAetherSelectedEndpointSupportsWireGuardAndGOOL(t *testing.T) {
	wg, ok := parseAetherSelectedEndpoint("wg", "[+] selected WireGuard endpoint 162.159.192.1:894 using aethernoize profile 'balanced'")
	if !ok || wg.Endpoint != "162.159.192.1:894" {
		t.Fatalf("WireGuard result = %#v, ok=%v", wg, ok)
	}
	gool, ok := parseAetherSelectedEndpoint("gool", "[+] gool ready: masque 162.159.197.3:443 carries wireguard 162.159.192.1:2408")
	if !ok || gool.Endpoint != "162.159.197.3:443" || gool.InnerEndpoint != "162.159.192.1:2408" {
		t.Fatalf("GOOL result = %#v, ok=%v", gool, ok)
	}
}

func TestParseAetherSelectedEndpointRejectsUnverifiedGOOLEdge(t *testing.T) {
	if hit, ok := parseAetherSelectedEndpoint("gool", "[+] using cloudflare edge 162.159.197.3:443 (outer) and 162.159.192.1:2408 (inner)"); ok {
		t.Fatalf("GOOL edge line before ready must not be accepted: %#v", hit)
	}
}

func TestAetherScanResultLimit(t *testing.T) {
	for _, test := range []struct {
		input int
		want  int
	}{
		{input: 0, want: 3},
		{input: 1, want: 1},
		{input: 3, want: 3},
		{input: 10, want: 3},
		{input: 25, want: 3},
	} {
		if got := aetherScanResultLimit(test.input); got != test.want {
			t.Errorf("aetherScanResultLimit(%d) = %d, want %d", test.input, got, test.want)
		}
	}
}

func TestAppendAetherScanHitSortsAndDeduplicates(t *testing.T) {
	var results []aetherScanHit
	appendAetherScanHit(&results, aetherScanHit{Endpoint: "162.159.1.1:443", PingMs: 42}, 10, false, nil)
	appendAetherScanHit(&results, aetherScanHit{Endpoint: "162.159.1.2:443", PingMs: 18}, 10, false, nil)
	appendAetherScanHit(&results, aetherScanHit{Endpoint: "162.159.1.1:443", PingMs: 25}, 10, false, nil)

	if len(results) != 2 {
		t.Fatalf("results = %d, want 2", len(results))
	}
	if results[0].Endpoint != "162.159.1.2:443" || results[0].PingMs != 18 {
		t.Fatalf("fastest result = %#v", results[0])
	}
	if results[1].Endpoint != "162.159.1.1:443" || results[1].PingMs != 25 {
		t.Fatalf("deduplicated result = %#v", results[1])
	}
}

func TestAppendAetherScanHitStreamsAndUpdatesCandidatesAtSmallLimits(t *testing.T) {
	var results []aetherScanHit
	var streamed []aetherScanHit
	onResult := func(hit aetherScanHit) {
		streamed = append(streamed, hit)
	}
	appendAetherScanHit(&results, aetherScanHit{
		Endpoint: "162.159.1.1:443", PingMs: 42,
	}, 1, false, onResult)
	appendAetherScanHit(&results, aetherScanHit{
		Endpoint: "162.159.1.1:443", PingMs: 19,
	}, 1, false, onResult)

	if len(streamed) != 2 {
		t.Fatalf("live updates = %d, want 2", len(streamed))
	}
	if streamed[1].PingMs != 19 {
		t.Fatalf("latest live RTT = %v, want 19ms", streamed[1].PingMs)
	}
	if len(results) != 1 || results[0].PingMs != 19 {
		t.Fatalf("retained result = %#v, want the updated verified candidate", results)
	}
}

func TestAppendAetherScanHitKeepsFinalSelectionWithinLimit(t *testing.T) {
	var results []aetherScanHit
	appendAetherScanHit(&results, aetherScanHit{Endpoint: "162.159.1.1:443", PingMs: 40}, 2, false, nil)
	appendAetherScanHit(&results, aetherScanHit{Endpoint: "162.159.1.2:443", PingMs: 50}, 2, false, nil)
	appendAetherScanHit(&results, aetherScanHit{Endpoint: "162.159.1.3:443", PingMs: 60}, 2, false, nil)
	appendAetherScanHit(&results, aetherScanHit{Endpoint: "162.159.1.4:443", PingMs: 10}, 2, true, nil)

	if len(results) != 2 {
		t.Fatalf("results = %d, want 2", len(results))
	}
	if results[0].Endpoint != "162.159.1.4:443" || results[1].Endpoint != "162.159.1.1:443" {
		t.Fatalf("results not sorted to retain the fastest final selection: %#v", results)
	}
}

func TestAppendAetherScanHitKeepsSlowerFinalSelectionWithinLimit(t *testing.T) {
	var results []aetherScanHit
	appendAetherScanHit(&results, aetherScanHit{Endpoint: "162.159.1.1:443", PingMs: 12}, 3, false, nil)
	appendAetherScanHit(&results, aetherScanHit{Endpoint: "162.159.1.2:443", PingMs: 18}, 3, false, nil)
	appendAetherScanHit(&results, aetherScanHit{Endpoint: "162.159.1.3:443", PingMs: 24}, 3, false, nil)
	appendAetherScanHit(&results, aetherScanHit{Endpoint: "162.159.1.4:443", PingMs: 90}, 3, true, nil)

	if len(results) != 3 {
		t.Fatalf("results = %d, want 3", len(results))
	}
	if results[0].Endpoint != "162.159.1.1:443" ||
		results[1].Endpoint != "162.159.1.2:443" ||
		results[2].Endpoint != "162.159.1.4:443" {
		t.Fatalf("slower final selection was not retained with RTT ordering: %#v", results)
	}
}

func TestAppendAetherScanHitRetainsFastestWhenLimitReached(t *testing.T) {
	var results []aetherScanHit
	appendAetherScanHit(&results, aetherScanHit{Endpoint: "162.159.1.1:443", PingMs: 40}, 2, false, nil)
	appendAetherScanHit(&results, aetherScanHit{Endpoint: "162.159.1.2:443", PingMs: 50}, 2, false, nil)
	appendAetherScanHit(&results, aetherScanHit{Endpoint: "162.159.1.3:443", PingMs: 10}, 2, false, nil)

	if len(results) != 2 || results[0].Endpoint != "162.159.1.3:443" || results[1].Endpoint != "162.159.1.1:443" {
		t.Fatalf("results did not retain the fastest endpoints: %#v", results)
	}
}

func TestAppendAetherScanHitNotifiesFinalDuplicate(t *testing.T) {
	var results []aetherScanHit
	hit := aetherScanHit{Endpoint: "162.159.1.1:443", PingMs: 20}
	appendAetherScanHit(&results, hit, 10, false, nil)
	var notified []aetherScanHit
	appendAetherScanHit(&results, hit, 10, true, func(result aetherScanHit) {
		notified = append(notified, result)
	})
	if len(notified) != 1 || notified[0].Endpoint != hit.Endpoint {
		t.Fatalf("final duplicate notification = %#v", notified)
	}
}

func TestAetherScanWaitsForConfiguredExitAcceptance(t *testing.T) {
	if !aetherScanNeedsExitAcceptance(map[string]string{"AETHER_EXIT_LOC": "DE"}) {
		t.Fatal("AETHER_EXIT_LOC must require exit acceptance")
	}
	if aetherScanNeedsExitAcceptance(map[string]string{"AETHER_SCAN": "balanced"}) {
		t.Fatal("scan without an exit rule must not wait for acceptance")
	}
}

func TestParseAetherMasqueSniMove(t *testing.T) {
	sni := parseAetherMasqueSniMove("the scan reached gateways only with the server name cloudflare-ech.com; switching to it")
	if sni != "cloudflare-ech.com" {
		t.Fatalf("MASQUE SNI = %q, want cloudflare-ech.com", sni)
	}
}

func TestParseAetherRttMicroseconds(t *testing.T) {
	ping, ok := parseAetherRttMs("250µs")
	if !ok || ping != 0.25 {
		t.Fatalf("RTT = %v, ok=%v; want 0.25 ms", ping, ok)
	}
}

func TestParseAetherCandidateRttIsMetadataOnly(t *testing.T) {
	endpoint, ping, ok := parseAetherCandidateRtt("masque candidate ok 162.159.197.3:443 rtt=84ms")
	if !ok || endpoint != "162.159.197.3:443" || ping != 84 {
		t.Fatalf("candidate RTT = %q, %v, ok=%v", endpoint, ping, ok)
	}
	if _, selected := parseAetherSelectedEndpoint("masque", "masque candidate ok 162.159.197.3:443 rtt=84ms"); selected {
		t.Fatal("candidate RTT must not be accepted as a selected/verified endpoint")
	}
}

func TestWorkerSniSpoofRequestDecodesFlutterFields(t *testing.T) {
	raw := `{"command":"start","sniSpoof":{"listen":"127.0.0.1:10443","connect":"104.17.148.22:443","sni":"www.speedtest.net","method":"wrong-ack"}}`
	var req request
	if err := json.Unmarshal([]byte(raw), &req); err != nil {
		t.Fatal(err)
	}
	if req.SniSpoof == nil {
		t.Fatal("SniSpoof config was not decoded")
	}
	if req.SniSpoof.Listen != "127.0.0.1:10443" || req.SniSpoof.Connect != "104.17.148.22:443" || req.SniSpoof.SNI != "www.speedtest.net" || req.SniSpoof.Method != "wrong-ack" {
		t.Fatalf("decoded SniSpoof config = %#v", req.SniSpoof)
	}
}
