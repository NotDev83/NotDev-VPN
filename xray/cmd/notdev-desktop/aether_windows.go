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
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	aetherSocksAddress = "127.0.0.1:1819"
	aetherUpstreamURL  = "socks5://127.0.0.1:10833"
)

type aetherRuntime struct {
	cmd     *exec.Cmd
	done    chan struct{}
	waitErr error
	log     *os.File
}

var (
	aetherMu          sync.Mutex
	aetherProvisionMu sync.Mutex
	aetherProc        *aetherRuntime
)

// aetherProtocolFlag maps the validated request protocol to the Aether CLI mode.
func aetherProtocolFlag(protocol string) string {
	switch protocol {
	case "wg":
		return "--wg"
	case "gool":
		return "--gool"
	default:
		return "--masque"
	}
}

// aetherTlsFingerprintArguments mirrors PattNG's AetherFingerprint.arguments.
// The same helper is used by endpoint scans and normal Aether connections.
func aetherTlsFingerprintArguments(settings map[string]string) []string {
	profile := strings.ToLower(strings.TrimSpace(settings["AETHER_TLS_FINGERPRINT"]))
	switch profile {
	case "", "chrome":
		return []string{
			"--tls-ciphers", "ALL:!aPSK:!ECDSA+SHA1:!3DES",
			"--tls-groups", "X25519MLKEM768:X25519:P-256:P-384",
			"--tls-sigalgs", "mldsa44:mldsa65:mldsa87:ecdsa_secp256r1_sha256:rsa_pss_rsae_sha256:rsa_pkcs1_sha256:ecdsa_secp384r1_sha384:rsa_pss_rsae_sha384:rsa_pkcs1_sha384:rsa_pss_rsae_sha512:rsa_pkcs1_sha512",
			"--tls-cert-compression", "brotli",
			"--tls-alps", "new",
			"--tls-trust-anchors", "44947.2.1:44947.2.6:44947.2.13:44947.2.14:44947.2.15:44947.2.18:44947.2.19:44947.2.20:52580.200109.1.7:52580.200109.1.8:52580.200109.1.9:52580.200109.1.10:52580.200109.1.11:52580.200109.1.12:52580.200109.1.13:52580.200109.1.18:52580.200109.1.19:11129.9.1:11129.9.4:11129.9.5:11129.9.6:11129.9.7:11129.9.8:11129.9.10:11129.9.11:11129.9.12:11129.9.13:11129.9.15",
			"--tls-server-padding", "6000",
			"--enable-grease-sigalgs",
			"--enable-ech-grease",
		}
	case "chrome-120":
		return []string{
			"--tls-ciphers", "ALL:!aPSK:!ECDSA+SHA1:!3DES",
			"--tls-groups", "X25519:P-256:P-384",
			"--tls-sigalgs", "ecdsa_secp256r1_sha256:rsa_pss_rsae_sha256:rsa_pkcs1_sha256:ecdsa_secp384r1_sha384:rsa_pss_rsae_sha384:rsa_pkcs1_sha384:rsa_pss_rsae_sha512:rsa_pkcs1_sha512",
			"--tls-cert-compression", "brotli",
			"--tls-alps", "old",
			"--enable-ech-grease",
		}
	case "firefox":
		return []string{
			"--tls-ciphers", "ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-RSA-AES128-SHA:ECDHE-RSA-AES256-SHA:AES128-GCM-SHA256:AES256-GCM-SHA384:AES128-SHA:AES256-SHA",
			"--tls13-ciphers", "TLS_AES_128_GCM_SHA256:TLS_CHACHA20_POLY1305_SHA256:TLS_AES_256_GCM_SHA384",
			"--tls-groups", "X25519MLKEM768:X25519:P-256:P-384:P-521",
			"--tls-key-shares", "X25519MLKEM768:X25519:P-256",
			"--tls-sigalgs", "ecdsa_secp256r1_sha256:ecdsa_secp384r1_sha384:ecdsa_secp521r1_sha512:rsa_pss_rsae_sha256:rsa_pss_rsae_sha384:rsa_pss_rsae_sha512:rsa_pkcs1_sha256:rsa_pkcs1_sha384:rsa_pkcs1_sha512:ecdsa_sha1:rsa_pkcs1_sha1",
			"--tls-cert-compression", "zlib:brotli:zstd",
			"--disable-session-ticket",
			"--disable-extension-permutation",
			"--disable-grease",
			"--enable-ech-grease",
		}
	case "semi-python":
		return []string{
			"--tls-ciphers", "ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:ECDHE-ECDSA-AES256-SHA:ECDHE-RSA-AES256-SHA:ECDHE-ECDSA-AES128-SHA256:ECDHE-RSA-AES128-SHA256",
			"--tls13-ciphers", "TLS_AES_256_GCM_SHA384:TLS_CHACHA20_POLY1305_SHA256:TLS_AES_128_GCM_SHA256",
			"--tls-groups", "X25519MLKEM768:X25519:P-256:P-384:P-521",
			"--tls-sigalgs", "mldsa65:mldsa87:mldsa44:ecdsa_secp256r1_sha256:ecdsa_secp384r1_sha384:ecdsa_secp521r1_sha512:ed25519:rsa_pss_rsae_sha256:rsa_pss_rsae_sha384:rsa_pss_rsae_sha512:rsa_pkcs1_sha256:rsa_pkcs1_sha384:rsa_pkcs1_sha512",
			"--disable-grease",
			"--disable-ocsp-stapling",
			"--disable-sct",
			"--disable-extension-permutation",
		}
	case "go":
		return []string{
			"--tls-ciphers", "ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:ECDHE-ECDSA-AES128-SHA:ECDHE-RSA-AES128-SHA:ECDHE-ECDSA-AES256-SHA:ECDHE-RSA-AES256-SHA",
			"--tls-groups", "X25519MLKEM768:X25519:P-256:P-384:P-521",
			"--tls-sigalgs", "mldsa44:mldsa65:mldsa87:rsa_pss_rsae_sha256:ecdsa_secp256r1_sha256:ed25519:rsa_pss_rsae_sha384:rsa_pss_rsae_sha512:rsa_pkcs1_sha256:rsa_pkcs1_sha384:rsa_pkcs1_sha512:ecdsa_secp384r1_sha384:ecdsa_secp521r1_sha512",
			"--disable-grease",
			"--disable-session-ticket",
			"--disable-extension-permutation",
		}
	default:
		// Unknown or stale settings safely retain PattNG's default Chrome profile.
		return aetherTlsFingerprintArguments(map[string]string{"AETHER_TLS_FINGERPRINT": "chrome"})
	}
}

var (
	errAetherStartCanceled = errors.New("connection attempt canceled")
	errAetherStartExited   = errors.New("Aether process exited before SOCKS was ready")
	errAetherStartTimeout  = errors.New("Aether startup timed out")
)

// waitForAetherReady isolates the startup state machine so every exit path can be
// covered deterministically without launching the real Aether executable.
func waitForAetherReady(cancel, done <-chan struct{}, ticks, timeout <-chan time.Time, probe func() bool) error {
	for {
		select {
		case <-cancel:
			return errAetherStartCanceled
		case <-done:
			return errAetherStartExited
		case <-timeout:
			return errAetherStartTimeout
		case <-ticks:
			if probe != nil && probe() {
				// A process that exits at the same moment its port opens is not ready.
				select {
				case <-done:
					return errAetherStartExited
				default:
					return nil
				}
			}
		}
	}
}

func startAetherWindows(root string, req request, cancel <-chan struct{}) error {
	stopAetherWindows()

	exe := filepath.Join(root, "aether", "aether.exe")
	if _, err := os.Stat(exe); err != nil {
		return fmt.Errorf("Aether executable missing: %w", err)
	}
	// Never mistake another app's listener (or another Aether instance) for ours.
	if conn, err := net.DialTimeout("tcp", aetherSocksAddress, 250*time.Millisecond); err == nil {
		_ = conn.Close()
		return fmt.Errorf("Aether SOCKS port %s is already in use", aetherSocksAddress)
	}
	configDir := strings.TrimSpace(req.AetherConfigDir)
	if configDir == "" {
		return errors.New("Aether data directory was not provided")
	}
	absoluteDir, err := filepath.Abs(configDir)
	if err != nil {
		return fmt.Errorf("resolve Aether data directory: %w", err)
	}
	if err := os.MkdirAll(absoluteDir, 0700); err != nil {
		return fmt.Errorf("create Aether data directory: %w", err)
	}

	protocol := strings.ToLower(strings.TrimSpace(req.AetherProtocol))
	if protocol == "" {
		protocol = "masque"
	}
	if protocol != "masque" && protocol != "wg" && protocol != "gool" {
		return fmt.Errorf("unsupported Aether protocol %q", protocol)
	}
	if err := ensureAetherIdentities(exe, absoluteDir, req.AetherEnvironment, aetherUpstreamURL, protocol); err != nil {
		return err
	}

	logPath := filepath.Join(absoluteDir, "aether.log")
	logFile, err := os.OpenFile(logPath, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0600)
	if err != nil {
		return fmt.Errorf("open Aether log: %w", err)
	}

	protocolFlag := aetherProtocolFlag(protocol)
	scanMode := strings.TrimSpace(req.AetherEnvironment["AETHER_SCAN"])
	if scanMode == "" {
		scanMode = "balanced"
	}
	args := []string{
		protocolFlag,
		"--scan", scanMode,
		"--bind", aetherSocksAddress,
		"--upstream", aetherUpstreamURL,
		"--stats",
	}
	args = append(args, aetherTlsFingerprintArguments(req.AetherEnvironment)...)
	cmd := exec.Command(exe, args...)
	cmd.Dir = absoluteDir
	cmd.Stdout = logFile
	cmd.Stderr = logFile
	cmd.Env = append(aetherEnvironment(os.Environ(), absoluteDir, req.AetherEnvironment, protocol), "AETHER_PROTOCOL="+protocol)
	if err := cmd.Start(); err != nil {
		_ = logFile.Close()
		return fmt.Errorf("launch Aether: %w", err)
	}

	runtime := &aetherRuntime{cmd: cmd, done: make(chan struct{}), log: logFile}
	aetherMu.Lock()
	aetherProc = runtime
	aetherMu.Unlock()
	go func() {
		runtime.waitErr = cmd.Wait()
		close(runtime.done)
	}()

	if protocol == "gool" {
		writeState("Aether · Connecting via GOOL…")
	} else {
		writeState("Aether · Connecting to WARP…")
	}
	ticker := time.NewTicker(250 * time.Millisecond)
	defer ticker.Stop()
	timeout := time.NewTimer(15 * time.Minute)
	defer timeout.Stop()

	probe := func() bool {
		conn, dialErr := net.DialTimeout("tcp", aetherSocksAddress, 350*time.Millisecond)
		if dialErr != nil {
			return false
		}
		_ = conn.Close()
		return true
	}
	waitErr := waitForAetherReady(cancel, runtime.done, ticker.C, timeout.C, probe)
	if errors.Is(waitErr, errAetherStartCanceled) {
		stopAetherWindows()
		return waitErr
	}
	if errors.Is(waitErr, errAetherStartExited) {
		clearAetherRuntime(runtime)
		_ = runtime.log.Close()
		if runtime.waitErr == nil {
			runtime.waitErr = errors.New("process exited before its SOCKS5 listener was ready")
		}
		return fmt.Errorf("Aether exited before ready: %w; log: %s", runtime.waitErr, aetherLogTail(logPath))
	}
	if errors.Is(waitErr, errAetherStartTimeout) {
		stopAetherWindows()
		return fmt.Errorf("Aether did not establish its tunnel within 15 minutes; log: %s", aetherLogTail(logPath))
	}
	if waitErr != nil {
		stopAetherWindows()
		return fmt.Errorf("wait for Aether startup: %w", waitErr)
	}
	writeState("Aether · Connected")
	return nil
}

type aetherIdentityFile struct {
	name string
	file string
}

// GOOL reuses the MASQUE identity and provisions its own inner WireGuard identity.
func aetherIdentityFiles(protocol string) []aetherIdentityFile {
	switch protocol {
	case "masque":
		return []aetherIdentityFile{{name: "masque", file: "aether-masque.toml"}}
	case "wg":
		return []aetherIdentityFile{{name: "wg", file: "aether-wg.toml"}}
	case "gool":
		return []aetherIdentityFile{
			{name: "masque", file: "aether-masque.toml"},
			{name: "gool", file: "aether-masque-gool.toml"},
		}
	default:
		return []aetherIdentityFile{
			{name: "masque", file: "aether-masque.toml"},
			{name: "wg", file: "aether-wg.toml"},
		}
	}
}

func ensureAetherIdentities(exe, configDir string, settings map[string]string, upstream, protocol string) error {
	aetherProvisionMu.Lock()
	defer aetherProvisionMu.Unlock()
	if strings.TrimSpace(configDir) == "" {
		return errors.New("Aether data directory was not provided")
	}
	absoluteDir, err := filepath.Abs(configDir)
	if err != nil {
		return fmt.Errorf("resolve Aether data directory: %w", err)
	}
	if err := os.MkdirAll(absoluteDir, 0700); err != nil {
		return fmt.Errorf("create Aether data directory: %w", err)
	}
	configDir = absoluteDir
	identities := aetherIdentityFiles(protocol)
	for _, identity := range identities {
		path := filepath.Join(configDir, identity.file)
		if info, err := os.Stat(path); err == nil && info.Size() > 0 {
			continue
		}
		env := append(aetherEnvironment(os.Environ(), configDir, settings, identity.name), "AETHER_REGISTER="+identity.name)
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
		args := []string{}
		if upstream != "" {
			args = append(args, "--upstream", upstream)
		}
		cmd := exec.CommandContext(ctx, exe, args...)
		cmd.Dir = configDir
		cmd.Env = env
		output, err := cmd.CombinedOutput()
		cancel()
		if err != nil {
			return fmt.Errorf("register Aether %s identity: %w; %s", identity.name, err, strings.TrimSpace(string(output)))
		}
		info, err := os.Stat(path)
		if err != nil || info.Size() == 0 {
			return fmt.Errorf("Aether %s registration completed without creating %s: %s", identity.name, path, strings.TrimSpace(string(output)))
		}
	}
	return nil
}

// renewAetherMasqueIdentity registers a fresh MASQUE identity atomically.
func renewAetherMasqueIdentity(exe, configDir, upstream string) error {
	return renewAetherIdentity(exe, configDir, "masque", upstream)
}

// renewAetherWgIdentity registers a fresh WireGuard/WARP identity atomically.
func renewAetherWgIdentity(exe, configDir, upstream string) error {
	return renewAetherIdentity(exe, configDir, "wg", upstream)
}

// MASQUE and WireGuard have separate config and last-connection files.
// Register into a temporary file first; only replace the active identity after validation.
func renewAetherIdentity(exe, configDir, protocol, upstream string) error {
	if protocol != "masque" && protocol != "wg" {
		return fmt.Errorf("unsupported Aether identity protocol %q", protocol)
	}
	aetherProvisionMu.Lock()
	defer aetherProvisionMu.Unlock()
	if strings.TrimSpace(configDir) == "" {
		return errors.New("Aether data directory was not provided")
	}
	if err := os.MkdirAll(configDir, 0700); err != nil {
		return fmt.Errorf("create Aether data directory: %w", err)
	}

	fileName := "aether-masque.toml"
	configVariable := "AETHER_MASQUE_CONFIG"
	if protocol == "wg" {
		fileName = "aether-wg.toml"
		configVariable = "AETHER_WG_CONFIG"
	}
	original := filepath.Join(configDir, fileName)
	temp := filepath.Join(configDir, fmt.Sprintf("aether-%s-renew-%d.toml", protocol, time.Now().UnixNano()))
	defer os.Remove(temp)

	env := aetherEnvironment(os.Environ(), configDir, nil, protocol)
	filtered := env[:0]
	for _, entry := range env {
		name, _, _ := strings.Cut(entry, "=")
		if !strings.EqualFold(name, configVariable) && !strings.EqualFold(name, "AETHER_REGISTER") {
			filtered = append(filtered, entry)
		}
	}
	env = append(filtered, configVariable+"="+temp, "AETHER_REGISTER="+protocol)

	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	args := []string{}
	if strings.TrimSpace(upstream) != "" {
		args = append(args, "--upstream", upstream)
	}
	cmd := exec.CommandContext(ctx, exe, args...)
	cmd.Dir = configDir
	cmd.Env = env
	output, err := cmd.CombinedOutput()
	if err != nil {
		return fmt.Errorf("register fresh Aether %s identity: %w; %s", protocol, err, strings.TrimSpace(string(output)))
	}
	info, err := os.Stat(temp)
	if err != nil || info.Size() == 0 {
		return fmt.Errorf("Aether %s registration did not create a valid identity: %s", protocol, strings.TrimSpace(string(output)))
	}

	backup := original + ".renew-backup"
	_ = os.Remove(backup)
	hadOriginal := false
	if _, err := os.Stat(original); err == nil {
		if err := os.Rename(original, backup); err != nil {
			return fmt.Errorf("preserve current Aether %s identity: %w", protocol, err)
		}
		hadOriginal = true
	}
	if err := os.Rename(temp, original); err != nil {
		if hadOriginal {
			_ = os.Rename(backup, original)
		}
		return fmt.Errorf("activate renewed Aether %s identity: %w", protocol, err)
	}
	if hadOriginal {
		_ = os.Remove(backup)
	}
	_ = os.Remove(filepath.Join(configDir, strings.TrimSuffix(fileName, ".toml")+"-lastconn.toml"))
	return nil
}

func aetherEnvironment(inherited []string, configDir string, settings map[string]string, protocol string) []string {
	env := make([]string, 0, len(inherited)+6)
	for _, entry := range inherited {
		name, _, _ := strings.Cut(entry, "=")
		upper := strings.ToUpper(name)
		if strings.HasPrefix(upper, "AETHER_") || upper == "RUST_LOG" || upper == "NO_COLOR" {
			continue
		}
		env = append(env, entry)
	}
	env = append(env,
		"AETHER_CONFIG="+filepath.Join(configDir, "aether.toml"),
		"AETHER_MASQUE_CONFIG="+filepath.Join(configDir, "aether-masque.toml"),
		"AETHER_WG_CONFIG="+filepath.Join(configDir, "aether-wg.toml"),
		"AETHER_LOG_LEVEL=info",
		"NO_COLOR=1",
	)
	allowed := map[string]bool{
		"AETHER_SCAN": true, "AETHER_IP": true, "AETHER_NOIZE": true, "AETHER_DNS": true,
		"AETHER_EXIT_LOC": true, "AETHER_HANDSHAKE_VIA": true,
		"AETHER_PEER":         true,
		"AETHER_MASQUE_HTTP2": true, "AETHER_MASQUE_SNI": true,
		"AETHER_ECH": true, "AETHER_ECH_DNS": true, "AETHER_ECH_DOMAIN": true,
		"AETHER_MASQUE_H2_FRAGMENT":      true,
		"AETHER_MASQUE_H2_FRAGMENT_SIZE": true, "AETHER_MASQUE_H2_FRAGMENT_DELAY": true,
		"AETHER_WG_KEEPALIVE": true, "AETHER_WG_NO_PROFILE_RETRY": true,
		"AETHER_NAT64": true, "AETHER_GOOL_INNER": true,
	}
	if (protocol == "masque" || protocol == "gool") && settings["AETHER_MASQUE_HTTP2"] == "0" {
		allowed["AETHER_OPENER"] = true
	}
	if protocol == "wg" {
		allowed["AETHER_WG_PEER"] = true
	}
	for key, value := range settings {
		if allowed[key] && strings.TrimSpace(value) != "" {
			env = append(env, key+"="+value)
		}
	}
	return env
}

func clearAetherRuntime(runtime *aetherRuntime) {
	aetherMu.Lock()
	if aetherProc == runtime {
		aetherProc = nil
	}
	aetherMu.Unlock()
}

func stopAetherWindows() {
	aetherMu.Lock()
	runtime := aetherProc
	aetherProc = nil
	aetherMu.Unlock()
	if runtime == nil {
		return
	}

	ctx, cancel := context.WithTimeout(context.Background(), 1500*time.Millisecond)
	_ = exec.CommandContext(ctx, "taskkill.exe", "/T", "/F", "/PID", strconv.Itoa(runtime.cmd.Process.Pid)).Run()
	cancel()
	select {
	case <-runtime.done:
	case <-time.After(1500 * time.Millisecond):
		_ = runtime.cmd.Process.Kill()
		select {
		case <-runtime.done:
		case <-time.After(1500 * time.Millisecond):
		}
	}
	_ = runtime.log.Close()
}

func aetherLogTail(path string) string {
	file, err := os.Open(path)
	if err != nil {
		return ""
	}
	defer file.Close()

	lines := make([]string, 0, 35)
	scanner := bufio.NewScanner(file)
	scanner.Buffer(make([]byte, 4096), 1024*1024)
	for scanner.Scan() {
		lines = append(lines, scanner.Text())
		if len(lines) > 35 {
			lines = lines[1:]
		}
	}
	return strings.TrimSpace(strings.Join(lines, " | "))
}
