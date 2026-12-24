//go:build windows

package main

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"net"
	"notdev/xray"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	"golang.org/x/sys/windows"
)

var (
	aetherCandidateLine      = regexp.MustCompile(`(?:(?:wg|wireguard|masque)\s+)?candidate ok\s+(\S+)\s+rtt=(\S+)`)
	aetherSelectedMasqueLine = regexp.MustCompile(`selected MASQUE gateway (\S+)(?: \(rtt ([^ )]+)\))?`)
	aetherSelectedWgLine     = regexp.MustCompile(`selected WireGuard endpoint (\S+)(?:.*?rtt ([^ )]+))?`)
	aetherGoolReadyLine      = regexp.MustCompile(`gool ready: masque (\S+) carries wireguard (\S+)`)
	aetherExitAcceptedLine   = regexp.MustCompile(`exit location \S+ accepted`)
	aetherExitRejectedLine   = regexp.MustCompile(`exit location \S+ rejected`)
	aetherMasqueSniMoveLine  = regexp.MustCompile(`the scan reached gateways only with the server name ([^ \t\n\x0B\f\r;]+); switching to it`)
)

type aetherScanHit struct {
	Endpoint      string  `json:"endpoint"`
	PingMs        float64 `json:"pingMs"`
	InnerEndpoint string  `json:"innerEndpoint,omitempty"`
	MasqueSni     string  `json:"masqueSni,omitempty"`
}

const processSuspendResumeAccess = 0x0800

var (
	aetherNTDLL         = windows.NewLazySystemDLL("ntdll.dll")
	aetherNtSuspendProc = aetherNTDLL.NewProc("NtSuspendProcess")
	aetherNtResumeProc  = aetherNTDLL.NewProc("NtResumeProcess")
)

func setAetherProcessPaused(pid int, paused bool) error {
	handle, err := windows.OpenProcess(processSuspendResumeAccess, false, uint32(pid))
	if err != nil {
		return fmt.Errorf("open Aether scanner process: %w", err)
	}
	defer windows.CloseHandle(handle)

	proc := aetherNtResumeProc
	action := "resume"
	if paused {
		proc = aetherNtSuspendProc
		action = "pause"
	}
	status, _, _ := proc.Call(uintptr(handle))
	if status != 0 {
		return fmt.Errorf("could not %s Aether scanner (NTSTATUS 0x%08x)", action, uint32(status))
	}
	return nil
}

// Aether's ironclad mode emits "candidate ok" only after a real HTTP data-plane
// round trip. Those verified candidates are streamed live; the final selection is
// retained as a fallback and the returned list is sorted by measured RTT.
func parseAetherSelectedEndpoint(protocol, line string) (aetherScanHit, bool) {
	var match []string
	switch protocol {
	case "masque":
		match = aetherSelectedMasqueLine.FindStringSubmatch(line)
	case "wg":
		match = aetherSelectedWgLine.FindStringSubmatch(line)
	case "gool":
		match = aetherGoolReadyLine.FindStringSubmatch(line)
	default:
		return aetherScanHit{}, false
	}
	if len(match) < 2 {
		return aetherScanHit{}, false
	}
	endpoint := normalizeAetherEndpoint(match[1])
	if endpoint == "" {
		return aetherScanHit{}, false
	}
	hit := aetherScanHit{Endpoint: endpoint}
	if protocol == "gool" {
		if len(match) > 2 {
			hit.InnerEndpoint = normalizeAetherEndpoint(match[2])
		}
	} else if len(match) > 2 && strings.TrimSpace(match[2]) != "" {
		if parsed, ok := parseAetherRttMs(match[2]); ok {
			hit.PingMs = parsed
		}
	}
	return hit, true
}

func parseAetherCandidateRtt(line string) (string, float64, bool) {
	match := aetherCandidateLine.FindStringSubmatch(line)
	if len(match) != 3 {
		return "", 0, false
	}
	endpoint := normalizeAetherEndpoint(match[1])
	ping, ok := parseAetherRttMs(match[2])
	return endpoint, ping, ok && endpoint != ""
}

func aetherScanResultLimit(requested int) int {
	const maxVerifiedResults = 3
	if requested < 1 || requested > maxVerifiedResults {
		return maxVerifiedResults
	}
	return requested
}

func sortAetherScanHits(results []aetherScanHit) {
	sort.SliceStable(results, func(i, j int) bool {
		left, right := results[i].PingMs, results[j].PingMs
		if left <= 0 {
			return false
		}
		if right <= 0 {
			return true
		}
		return left < right
	})
}

func appendAetherScanHit(results *[]aetherScanHit, hit aetherScanHit, limit int, final bool, onResult func(aetherScanHit)) {
	if hit.Endpoint == "" {
		return
	}
	if limit < 1 {
		limit = 10
	}
	for i := range *results {
		current := &(*results)[i]
		if current.Endpoint != hit.Endpoint || current.InnerEndpoint != hit.InnerEndpoint {
			continue
		}
		updated := false
		if hit.PingMs > 0 && (current.PingMs <= 0 || hit.PingMs < current.PingMs) {
			current.PingMs = hit.PingMs
			updated = true
		}
		if hit.MasqueSni != "" && current.MasqueSni != hit.MasqueSni {
			current.MasqueSni = hit.MasqueSni
			updated = true
		}
		updatedHit := *current
		if updated {
			sortAetherScanHits(*results)
		}
		if onResult != nil && (final || updated) {
			onResult(updatedHit)
		}
		return
	}
	*results = append(*results, hit)
	sortAetherScanHits(*results)
	if len(*results) > limit {
		if final {
			// The core's final selected gateway is the endpoint Aether actually chose
			// after its data-plane checks. Keep it even when its measured RTT is slower
			// than the provisional candidates; discard the slowest non-final candidate.
			finalIndex := -1
			for i := range *results {
				if (*results)[i].Endpoint == hit.Endpoint &&
					(*results)[i].InnerEndpoint == hit.InnerEndpoint {
					finalIndex = i
					break
				}
			}
			if finalIndex >= 0 {
				// Evict the slowest retained candidate other than the final selection.
				evictIndex := len(*results) - 1
				if evictIndex == finalIndex {
					evictIndex--
				}
				*results = append((*results)[:evictIndex], (*results)[evictIndex+1:]...)
				sortAetherScanHits(*results)
			} else {
				*results = (*results)[:limit]
			}
		} else {
			*results = (*results)[:limit]
		}
	}
	if onResult != nil {
		for _, kept := range *results {
			if kept.Endpoint == hit.Endpoint && kept.InnerEndpoint == hit.InnerEndpoint {
				onResult(kept)
				return
			}
		}
	}
}

func parseAetherMasqueSniMove(line string) string {
	match := aetherMasqueSniMoveLine.FindStringSubmatch(line)
	if len(match) != 2 {
		return ""
	}
	return strings.TrimSpace(match[1])
}

func aetherScanNeedsExitAcceptance(settings map[string]string) bool {
	return strings.TrimSpace(settings["AETHER_EXIT_LOC"]) != "" ||
		strings.TrimSpace(settings["AETHER_HANDSHAKE_VIA"]) != ""
}

func waitForAetherScanUpstream(port int, timeout time.Duration, cancel <-chan struct{}) error {
	address := net.JoinHostPort("127.0.0.1", strconv.Itoa(port))
	deadline := time.NewTimer(timeout)
	defer deadline.Stop()
	ticker := time.NewTicker(100 * time.Millisecond)
	defer ticker.Stop()
	for {
		conn, err := net.DialTimeout("tcp", address, 200*time.Millisecond)
		if err == nil {
			_ = conn.Close()
			return nil
		}
		select {
		case <-cancel:
			return errors.New("Aether scan canceled while opening its direct upstream")
		case <-deadline.C:
			return fmt.Errorf("the temporary direct upstream did not open its SOCKS listener on %s", address)
		case <-ticker.C:
		}
	}
}

// startAetherScanUpstream provides the same direct Freedom path used by PattNG's
// default Aether uplink. It is not the application's selected Exit Node.
func startAetherScanUpstream(req request, cancel <-chan struct{}) (string, func(), error) {
	if strings.TrimSpace(req.AetherUpstreamConfig) == "" {
		return "", func() {}, errors.New("the direct Aether scan upstream configuration was not provided")
	}
	port := req.AetherUpstreamPort
	if port < 1 || port > 65535 {
		port = 10833
	}
	controller := xray.NewController()
	if err := controller.Start(req.AetherUpstreamConfig, 0); err != nil {
		return "", func() {}, fmt.Errorf("start direct Aether scan upstream: %w", err)
	}
	cleanup := func() { _ = controller.Stop() }
	if err := waitForAetherScanUpstream(port, 5*time.Second, cancel); err != nil {
		cleanup()
		return "", func() {}, err
	}
	return fmt.Sprintf("socks5://127.0.0.1:%d", port), cleanup, nil
}

func normalizeAetherScanMode(mode string) string {
	mode = strings.TrimSpace(mode)
	if mode == "" {
		return "balanced"
	}
	if strings.EqualFold(mode, "stealth") {
		return "verified"
	}
	return mode
}

// aetherScanArguments mirrors PattNG's AetherArguments.Build(profile, port, scan: true).
// It passes the effective profile settings explicitly; the upstream remains direct and
// independent of the app's Exit Node / Proxy Chain.
func aetherScanArguments(protocol, bind, upstream string, settings map[string]string) []string {
	mode := normalizeAetherScanMode(settings["AETHER_SCAN"])
	args := []string{
		"--protocol", protocol,
		"--scan", mode,
		"--bind", bind,
		"--log-level", "info",
		"--no-quick-reconnect",
	}
	add := func(flag, key string) {
		value := strings.TrimSpace(settings[key])
		if value == "" || (value == "auto" && (flag == "--noize" || flag == "--opener" || flag == "--nat64")) {
			return
		}
		args = append(args, flag, value)
	}
	add("--ip", "AETHER_IP")
	add("--dns", "AETHER_DNS")
	if protocol != "masque" && protocol != "gool" || settings["AETHER_MASQUE_HTTP2"] != "1" {
		add("--noize", "AETHER_NOIZE")
	}
	add("--exit-loc", "AETHER_EXIT_LOC")
	add("--handshake-via", "AETHER_HANDSHAKE_VIA")
	if protocol == "masque" || protocol == "gool" {
		add("--masque-sni", "AETHER_MASQUE_SNI")
		if settings["AETHER_MASQUE_HTTP2"] == "1" {
			args = append(args, "--h2")
			if settings["AETHER_MASQUE_H2_FRAGMENT"] == "1" {
				args = append(args, "--fragment")
				add("--fragment-size", "AETHER_MASQUE_H2_FRAGMENT_SIZE")
				add("--fragment-delay", "AETHER_MASQUE_H2_FRAGMENT_DELAY")
			}
		} else {
			add("--opener", "AETHER_OPENER")
		}
		add("--ech", "AETHER_ECH")
		add("--ech-dns", "AETHER_ECH_DNS")
		add("--ech-domain", "AETHER_ECH_DOMAIN")
	}
	if protocol == "gool" {
		add("--nat64", "AETHER_NAT64")
		add("--gool-peer", "AETHER_GOOL_INNER")
	}
	if protocol == "wg" {
		add("--keepalive", "AETHER_WG_KEEPALIVE")
		if settings["AETHER_WG_NO_PROFILE_RETRY"] == "1" {
			args = append(args, "--no-profile-retry")
		}
	}
	args = append(args, aetherTlsFingerprintArguments(settings)...)
	if upstream != "" {
		args = append(args, "--upstream", upstream)
	}
	return args
}

// scanAetherWindows runs Aether's own ironclad scanner with the effective profile settings
// and a direct Freedom upstream. It streams data-plane-verified candidates and returns
// the fastest verified endpoints, subject to the requested output count.
func scanAetherWindows(root string, req request, parent context.Context, controls <-chan string, onResult func(aetherScanHit)) ([]aetherScanHit, error) {
	protocol := strings.ToLower(strings.TrimSpace(req.AetherProtocol))
	if protocol != "masque" && protocol != "wg" && protocol != "gool" {
		return nil, fmt.Errorf("unsupported Aether scan protocol %q", protocol)
	}

	configDir := strings.TrimSpace(req.AetherConfigDir)
	if configDir == "" {
		return nil, errors.New("Aether data directory was not provided")
	}
	absoluteDir, err := filepath.Abs(configDir)
	if err != nil {
		return nil, fmt.Errorf("resolve Aether data directory: %w", err)
	}
	if err := os.MkdirAll(absoluteDir, 0o700); err != nil {
		return nil, fmt.Errorf("create Aether data directory: %w", err)
	}

	exe := filepath.Join(root, "aether", "aether.exe")
	if _, err := os.Stat(exe); err != nil {
		return nil, fmt.Errorf("Aether executable missing: %w", err)
	}

	settings := make(map[string]string, len(req.AetherEnvironment)+1)
	for key, value := range req.AetherEnvironment {
		settings[key] = value
	}
	requestedScanMode := normalizeAetherScanMode(settings["AETHER_SCAN"])
	scanMode := "ironclad"
	settings["AETHER_SCAN"] = scanMode
	outputLimit := aetherScanResultLimit(req.AetherOutputCount)

	scanLogPath := filepath.Join(absoluteDir, "aether-scan.log")
	scanLog, err := os.OpenFile(scanLogPath, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		return nil, fmt.Errorf("open Aether endpoint scan log: %w", err)
	}
	defer scanLog.Close()
	writeScanLog := func(format string, values ...any) {
		_, _ = fmt.Fprintf(scanLog, format+"\n", values...)
		_ = scanLog.Sync()
	}
	transport := "not-applicable"
	if protocol == "masque" || protocol == "gool" {
		transport = "h3"
		if settings["AETHER_MASQUE_HTTP2"] == "1" {
			transport = "h2"
		}
	}
	writeScanLog("=== Aether endpoint scan started: protocol=%s mode=%s requestedMode=%s outputLimit=%d ip=%s dns=%s transport=%s sni=%s ===",
		protocol, scanMode, requestedScanMode, outputLimit, settings["AETHER_IP"], settings["AETHER_DNS"], transport, settings["AETHER_MASQUE_SNI"])

	upstream, closeUpstream, err := startAetherScanUpstream(req, parent.Done())
	if err != nil {
		writeScanLog("ERROR: direct upstream failed: %v", err)
		return nil, err
	}
	defer closeUpstream()

	if err := ensureAetherIdentities(exe, absoluteDir, settings, upstream, protocol); err != nil {
		writeScanLog("ERROR: Aether identity preparation failed: %v", err)
		return nil, err
	}

	args := aetherScanArguments(protocol, "127.0.0.1:0", upstream, settings)
	writeScanLog("Aether command: %s %s", exe, strings.Join(args, " "))

	timeoutSeconds := req.AetherScanTimeoutSeconds
	if timeoutSeconds < 10 || timeoutSeconds > 480 {
		timeoutSeconds = 480
	}
	ctx, cancel := context.WithTimeout(parent, time.Duration(timeoutSeconds)*time.Second)
	defer cancel()

	cmd := exec.CommandContext(ctx, exe, args...)
	cmd.Dir = absoluteDir
	scanProtocol := protocol
	if scanProtocol == "gool" {
		scanProtocol = "masque"
	}
	cmd.Env = append(aetherEnvironment(os.Environ(), absoluteDir, settings, scanProtocol), "AETHER_PROTOCOL="+scanProtocol)

	reader, writer, err := os.Pipe()
	if err != nil {
		return nil, fmt.Errorf("create Aether scanner output pipe: %w", err)
	}
	cmd.Stdout = writer
	cmd.Stderr = writer
	if err := cmd.Start(); err != nil {
		_ = reader.Close()
		_ = writer.Close()
		writeScanLog("ERROR: could not start Aether endpoint scanner: %v", err)
		return nil, fmt.Errorf("start Aether endpoint scanner: %w", err)
	}
	_ = writer.Close()

	lines := make(chan string, 512)
	go func() {
		defer close(lines)
		scanner := bufio.NewScanner(reader)
		scanner.Buffer(make([]byte, 4096), 1024*1024)
		for scanner.Scan() {
			line := scanner.Text()
			_, _ = scanLog.WriteString(line + "\n")
			lines <- line
		}
		_ = reader.Close()
	}()

	wait := make(chan error, 1)
	go func() { wait <- cmd.Wait() }()

	var selected *aetherScanHit
	var pendingExitHit *aetherScanHit
	var results []aetherScanHit
	var waitErr error
	finished := false
	paused := false
	needsExitAcceptance := aetherScanNeedsExitAcceptance(settings)

	masqueSni := strings.TrimSpace(settings["AETHER_MASQUE_SNI"])
	candidateRtts := make(map[string]float64)
	acceptLine := func(line string) {
		if endpoint, ping, ok := parseAetherCandidateRtt(line); ok {
			candidateRtts[endpoint] = ping
			if protocol != "gool" && !needsExitAcceptance {
				appendAetherScanHit(&results, aetherScanHit{
					Endpoint: endpoint, PingMs: ping, MasqueSni: masqueSni,
				}, outputLimit, false, onResult)
			}
			return
		}
		if movedSni := parseAetherMasqueSniMove(line); movedSni != "" {
			masqueSni = movedSni
			return
		}
		if selected != nil {
			return
		}
		if pendingExitHit != nil {
			if aetherExitAcceptedLine.MatchString(line) {
				hit := *pendingExitHit
				if hit.PingMs <= 0 {
					hit.PingMs = candidateRtts[hit.Endpoint]
				}
				hit.MasqueSni = masqueSni
				selected = &hit
				pendingExitHit = nil
				appendAetherScanHit(&results, hit, outputLimit, true, onResult)
				return
			}
			if aetherExitRejectedLine.MatchString(line) {
				pendingExitHit = nil
			}
			return
		}
		hit, ok := parseAetherSelectedEndpoint(protocol, line)
		if !ok {
			return
		}
		if hit.PingMs <= 0 {
			hit.PingMs = candidateRtts[hit.Endpoint]
		}
		hit.MasqueSni = masqueSni
		if needsExitAcceptance {
			pendingExitHit = &hit
			return
		}
		selected = &hit
		appendAetherScanHit(&results, hit, outputLimit, true, onResult)
	}

	for !finished && selected == nil {
		select {
		case action := <-controls:
			switch action {
			case "pause":
				if !paused && cmd.Process != nil {
					if err := setAetherProcessPaused(cmd.Process.Pid, true); err != nil {
						_ = cmd.Process.Kill()
						waitErr = <-wait
						finished = true
						waitErr = fmt.Errorf("pause Aether scan: %w", err)
					} else {
						paused = true
					}
				}
			case "resume":
				if paused && cmd.Process != nil {
					if err := setAetherProcessPaused(cmd.Process.Pid, false); err != nil {
						_ = cmd.Process.Kill()
						waitErr = <-wait
						finished = true
						waitErr = fmt.Errorf("resume Aether scan: %w", err)
					} else {
						paused = false
					}
				}
			}
		case line, ok := <-lines:
			if !ok {
				lines = nil
				continue
			}
			acceptLine(line)
		case waitErr = <-wait:
			finished = true
		case <-ctx.Done():
			if cmd.Process != nil {
				_ = cmd.Process.Kill()
			}
			waitErr = <-wait
			finished = true
		}
	}

	if selected != nil && !finished {
		if cmd.Process != nil {
			_ = cmd.Process.Kill()
		}
		waitErr = <-wait
		finished = true
	}
	if !finished && cmd.Process != nil {
		_ = cmd.Process.Kill()
		waitErr = <-wait
	}
	for line := range lines {
		acceptLine(line)
	}
	_ = reader.Close()

	sortAetherScanHits(results)
	if len(results) > 0 {
		for _, hit := range results {
			writeScanLog("RESULT: verified endpoint=%s pingMs=%.2f inner=%s sni=%s",
				hit.Endpoint, hit.PingMs, hit.InnerEndpoint, hit.MasqueSni)
		}
		if waitErr != nil && selected == nil {
			writeScanLog("WARNING: scanner exited after verified results: %v", waitErr)
		}
		_ = scanLog.Sync()
		return results, nil
	}
	_ = scanLog.Sync()
	if waitErr != nil {
		writeScanLog("ERROR: Aether scanner exited: %v", waitErr)
		return nil, fmt.Errorf("Aether did not select a verified %s endpoint: %w; log: %s", protocol, waitErr, aetherLogTail(scanLogPath))
	}
	if ctx.Err() != nil {
		writeScanLog("ERROR: scan stopped before a verified endpoint was selected: %v", ctx.Err())
		return nil, fmt.Errorf("Aether %s scan stopped before a verified endpoint was selected; log: %s", protocol, aetherLogTail(scanLogPath))
	}
	writeScanLog("ERROR: Aether did not select a verified %s endpoint", protocol)
	return nil, fmt.Errorf("Aether did not select a verified %s endpoint; log: %s", protocol, aetherLogTail(scanLogPath))
}

func parseAetherRttMs(value string) (float64, bool) {
	value = strings.TrimSpace(value)
	multiplier := 1.0
	switch {
	case strings.HasSuffix(value, "ms"):
		value = strings.TrimSuffix(value, "ms")
	case strings.HasSuffix(value, "µs"):
		value = strings.TrimSuffix(value, "µs")
		multiplier = 0.001
	case strings.HasSuffix(value, "μs"):
		value = strings.TrimSuffix(value, "μs")
		multiplier = 0.001
	case strings.HasSuffix(value, "us"):
		value = strings.TrimSuffix(value, "us")
		multiplier = 0.001
	case strings.HasSuffix(value, "s"):
		value = strings.TrimSuffix(value, "s")
		multiplier = 1000
	default:
		return 0, false
	}
	n, err := strconv.ParseFloat(strings.TrimSpace(value), 64)
	return n * multiplier, err == nil
}

func normalizeAetherEndpoint(value string) string {
	if strings.Count(value, ":") > 1 && !strings.HasPrefix(value, "[") {
		last := strings.LastIndex(value, ":")
		return "[" + value[:last] + "]" + value[last:]
	}
	return value
}
