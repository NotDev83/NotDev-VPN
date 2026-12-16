//go:build windows

package main

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"

	"golang.org/x/sys/windows"
	"notdev/xray"
)

var (
	aetherCandidateLine       = regexp.MustCompile(`(?:(?:wg|wireguard|masque)\\s+)?candidate ok\\s+(\\S+)\\s+rtt=(\\S+)`)
	aetherSelectedMasqueLine = regexp.MustCompile(`selected MASQUE gateway (\S+)(?: \(rtt ([^ )]+)\))?`)
	aetherSelectedWgLine     = regexp.MustCompile(`selected WireGuard endpoint (\S+)(?:.*?rtt ([^ )]+))?`)
	aetherGoolReadyLine      = regexp.MustCompile(`gool ready: masque (\S+) carries wireguard (\S+)`)
	aetherGoolEdgeLine       = regexp.MustCompile(`using cloudflare edge (\S+) \(outer\) and (\S+) \(inner\)`)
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

// PattN's scanner trusts the endpoint Aether finally selected after its tunnel/data-plane
// verification. Intermediate "candidate ok" lines are deliberately not imported: they are
// probes, not the final endpoint accepted for the running tunnel.
func parseAetherSelectedEndpoint(protocol, line string) (aetherScanHit, bool) {
	var match []string
	switch protocol {
	case "masque":
		match = aetherSelectedMasqueLine.FindStringSubmatch(line)
	case "wg":
		match = aetherSelectedWgLine.FindStringSubmatch(line)
	case "gool":
		match = aetherGoolReadyLine.FindStringSubmatch(line)
		if len(match) != 3 {
			match = aetherGoolEdgeLine.FindStringSubmatch(line)
		}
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
			return errors.New("Aether scan canceled while opening its Exit Node")
		case <-deadline.C:
			return fmt.Errorf("the temporary Xray Exit Node did not open its SOCKS listener on %s", address)
		case <-ticker.C:
		}
	}
}

// PattN opens a separate Xray exit for the scan. This keeps endpoint discovery on the same
// selected Exit Node as the eventual Aether profile without starting the user's TUN session.
func startAetherScanExit(root string, req request, cancel <-chan struct{}) (string, func(), error) {
	if strings.TrimSpace(req.AetherExitConfig) == "" {
		return "", func() {}, errors.New("the temporary Xray Exit Node configuration was not provided")
	}
	port := req.AetherUpstreamPort
	if port < 1 || port > 65535 {
		port = 10833
	}
	exitController := xray.NewController()
	if strings.TrimSpace(req.SSHConfig) != "" {
		if message := exitController.ConfigureSSH(req.SSHConfig); message != "" {
			return "", func() {}, fmt.Errorf("configure SSH Exit Node: %s", message)
		}
	}
	if err := exitController.Start(req.AetherExitConfig, 0); err != nil {
		return "", func() {}, fmt.Errorf("start temporary Xray Exit Node: %w", err)
	}
	cleanup := func() {
		stopPsiphonWindows()
		stopTorWindows()
		_ = stopFirefoxProxy()
		stopFirefoxCore()
		_ = exitController.Stop()
	}
	if err := waitForAetherScanUpstream(port, 5*time.Second, cancel); err != nil {
		cleanup()
		return "", func() {}, err
	}

	switch req.Exit {
	case "psiphon":
		if err := startPsiphonWindows(root, req, cancel); err != nil {
			cleanup()
			return "", func() {}, fmt.Errorf("start Psiphon Exit Node for Aether scan: %w", err)
		}
	case "tor":
		if err := startTorWindows(root, req, cancel); err != nil {
			cleanup()
			return "", func() {}, fmt.Errorf("start Tor Exit Node for Aether scan: %w", err)
		}
	case "firefox":
		if err := startFirefoxProxy(root, "127.0.0.1:10828"); err != nil {
			cleanup()
			return "", func() {}, fmt.Errorf("start Firefox VPN Exit Node for Aether scan: %w", err)
		}
	default:
		if req.FirefoxVPN {
			if err := startFirefoxProxy(root, ""); err != nil {
				cleanup()
				return "", func() {}, fmt.Errorf("start Firefox VPN for Aether scan: %w", err)
			}
		}
	}
	return fmt.Sprintf("socks5://127.0.0.1:%d", port), cleanup, nil
}

// scanAetherWindows runs Aether's own scanner with the same effective protocol settings as
// the profile and a temporary Xray Exit Node. Only Aether's final selected/verified endpoint
// is returned; raw candidate probes are never treated as healthy endpoints.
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
	if err := os.MkdirAll(absoluteDir, 0700); err != nil {
		return nil, fmt.Errorf("create Aether data directory: %w", err)
	}

	exe := filepath.Join(root, "aether", "aether.exe")
	if _, err := os.Stat(exe); err != nil {
		return nil, fmt.Errorf("Aether executable missing: %w", err)
	}

	upstream, closeExit, err := startAetherScanExit(root, req, parent.Done())
	if err != nil {
		return nil, err
	}
	defer closeExit()

	if err := ensureAetherIdentities(exe, absoluteDir, req.AetherEnvironment, upstream, protocol); err != nil {
		return nil, err
	}

	protocolFlag := aetherProtocolFlag(protocol)
	scanMode := strings.TrimSpace(req.AetherEnvironment["AETHER_SCAN"])
	if scanMode == "" {
		scanMode = "balanced"
	}
	args := []string{
		protocolFlag,
		"--scan", scanMode,
		"--bind", "127.0.0.1:0",
		"--log-level", "info",
		"--no-quick-reconnect",
	}
	if upstream != "" {
		args = append(args, "--upstream", upstream)
	}

	timeoutSeconds := req.AetherScanTimeoutSeconds
	if timeoutSeconds < 10 || timeoutSeconds > 150 {
		timeoutSeconds = 150
	}
	ctx, cancel := context.WithTimeout(parent, time.Duration(timeoutSeconds)*time.Second)
	defer cancel()

	scanLog, err := os.OpenFile(
		filepath.Join(absoluteDir, "aether.log"),
		os.O_CREATE|os.O_APPEND|os.O_WRONLY,
		0600,
	)
	if err != nil {
		return nil, fmt.Errorf("open Aether scan log: %w", err)
	}
	defer scanLog.Close()

	cmd := exec.CommandContext(ctx, exe, args...)
	cmd.Dir = absoluteDir
	settings := make(map[string]string, len(req.AetherEnvironment)+1)
	for key, value := range req.AetherEnvironment {
		settings[key] = value
	}
	settings["AETHER_SCAN"] = scanMode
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
	var waitErr error
	finished := false
	paused := false
	needsExitAcceptance := aetherScanNeedsExitAcceptance(settings)
	masqueSni := ""
	candidateRtts := make(map[string]float64)
	acceptLine := func(line string) {
		if endpoint, ping, ok := parseAetherCandidateRtt(line); ok {
			candidateRtts[endpoint] = ping
			if pendingExitHit != nil && pendingExitHit.Endpoint == endpoint {
				pendingExitHit.PingMs = ping
			}
			return
		}
		if movedSni := parseAetherMasqueSniMove(line); movedSni != "" {
			masqueSni = movedSni
			if pendingExitHit != nil {
				pendingExitHit.MasqueSni = movedSni
			}
			return
		}
		if selected != nil {
			return
		}
		if pendingExitHit != nil {
			if aetherExitAcceptedLine.MatchString(line) {
				hit := *pendingExitHit
				selected = &hit
				pendingExitHit = nil
				if onResult != nil {
					onResult(hit)
				}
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
		if onResult != nil {
			onResult(hit)
		}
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

	if selected != nil {
		return []aetherScanHit{*selected}, nil
	}
	_ = scanLog.Sync()
	if waitErr != nil {
		return nil, fmt.Errorf("Aether did not select a verified %s endpoint: %w; log: %s", protocol, waitErr, aetherLogTail(filepath.Join(absoluteDir, "aether.log")))
	}
	if ctx.Err() != nil {
		return nil, fmt.Errorf("Aether %s scan stopped before a verified endpoint was selected; log: %s", protocol, aetherLogTail(filepath.Join(absoluteDir, "aether.log")))
	}
	return nil, fmt.Errorf("Aether did not select a verified %s endpoint; log: %s", protocol, aetherLogTail(filepath.Join(absoluteDir, "aether.log")))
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
