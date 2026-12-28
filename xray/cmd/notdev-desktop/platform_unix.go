//go:build linux || darwin

package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"syscall"
	"time"
)

const exeSuffix = ""

const firefoxCoreName = "Firefox-VPN-Core"

// TUN needs a privileged helper (root-owned TUN device, routes and DNS
// restore) that does not exist yet on Linux/macOS. Proxy and System Proxy
// modes work unprivileged; VPN (TUN) mode fails clearly instead of half
// starting.
const tunSupported = false
const tunUnsupportedMessage = "TUN (VPN) mode is not available on Linux/macOS yet. Use System Proxy or Proxy mode."

func aetherExecutable(root string) string {
	return filepath.Join(root, "aether", "aether")
}

// desktopDataDir is where cores may write data/logs. The install location
// (/opt, /usr/lib, an AppImage mount) is read-only, so use the per-user
// cache directory, matching the Firefox core's data folder.
func desktopDataDir(root string) string {
	base, err := os.UserCacheDir()
	if err != nil || base == "" {
		return root
	}
	dir := filepath.Join(base, "NotDev VPN")
	if err := os.MkdirAll(dir, 0700); err != nil {
		return root
	}
	return dir
}

// prepareChildProcess puts the child in its own process group so the whole
// tree (Tor's lyrebird, Aether's pt helpers) can be signalled together.
func prepareChildProcess(cmd *exec.Cmd) {
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
}

// prepareTorProcess is prepareChildProcess plus the library path: the Tor
// expert bundle ships libevent/libssl/libcrypto beside the tor binary but
// without an $ORIGIN rpath, so the loader only finds them via
// LD_LIBRARY_PATH (Tor Browser sets the same variable).
func prepareTorProcess(cmd *exec.Cmd, torDir string) {
	prepareChildProcess(cmd)
	env := os.Environ()
	for _, key := range []string{"LD_LIBRARY_PATH", "DYLD_LIBRARY_PATH"} {
		value := torDir
		if existing := os.Getenv(key); existing != "" {
			value = torDir + string(os.PathListSeparator) + existing
		}
		env = append(env, key+"="+value)
	}
	cmd.Env = env
}

func signalProcessGroup(pid int, signal syscall.Signal) error {
	// Negative pid targets the process group created by prepareChildProcess.
	if err := syscall.Kill(-pid, signal); err != nil {
		// Fall back to the single process (group may already be gone).
		return syscall.Kill(pid, signal)
	}
	return nil
}

// killProcessTree asks the group to exit, then force-kills it. Callers wait
// on their own done channel afterwards, as on Windows.
func killProcessTree(cmd *exec.Cmd) {
	if cmd == nil || cmd.Process == nil {
		return
	}
	pid := cmd.Process.Pid
	_ = signalProcessGroup(pid, syscall.SIGTERM)
	// Give the tree a short grace period before SIGKILL; the caller's wait
	// is bounded separately and falls back to Process.Kill.
	deadline := time.Now().Add(900 * time.Millisecond)
	for time.Now().Before(deadline) {
		if err := syscall.Kill(pid, 0); err != nil {
			return
		}
		time.Sleep(50 * time.Millisecond)
	}
	_ = signalProcessGroup(pid, syscall.SIGKILL)
}

func setAetherProcessPaused(pid int, paused bool) error {
	signal := syscall.SIGCONT
	action := "resume"
	if paused {
		signal = syscall.SIGSTOP
		action = "pause"
	}
	if err := signalProcessGroup(pid, signal); err != nil {
		return fmt.Errorf("could not %s Aether scanner: %w", action, err)
	}
	return nil
}
