//go:build windows

package main

import (
	"context"
	"fmt"
	"os/exec"
	"path/filepath"
	"strconv"
	"time"

	"golang.org/x/sys/windows"
)

const exeSuffix = ".exe"

const firefoxCoreName = "Firefox-VPN-Core.exe"

// Windows TUN runs through Xray's Wintun inbound (elevated copy of the app).
const tunSupported = true
const tunUnsupportedMessage = ""

func aetherExecutable(root string) string {
	return filepath.Join(root, "aether", "aether.exe")
}

// desktopDataDir is where cores may write data/logs. On Windows the install
// folder is writable for the portable/per-user install, as before.
func desktopDataDir(root string) string { return root }

// prepareChildProcess is a no-op on Windows: taskkill /T walks the tree.
func prepareChildProcess(cmd *exec.Cmd) {}

// prepareTorProcess: on Windows the Tor DLLs sit beside tor.exe and the
// loader finds them without help.
func prepareTorProcess(cmd *exec.Cmd, torDir string) {}

func killProcessTree(cmd *exec.Cmd) {
	if cmd == nil || cmd.Process == nil {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 1500*time.Millisecond)
	_ = exec.CommandContext(ctx, "taskkill.exe", "/T", "/F", "/PID", strconv.Itoa(cmd.Process.Pid)).Run()
	cancel()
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
