//go:build windows

package main

import (
	"archive/zip"
	"bufio"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"syscall"
	"time"
	"unsafe"
)

const (
	detachedProcess       = 0x00000008
	createNewProcessGroup = 0x00000200
	wmDestroy             = 0x0002
	wmPaint               = 0x000F
	wmClose               = 0x0010
	wmEraseBkgnd          = 0x0014
	wmTimer               = 0x0113
	wmUpdaterClose        = 0x8001
	wsCaption             = 0x00C00000
	wsSysMenu              = 0x00080000
	wsVisible              = 0x10000000
	dtLeft                = 0x00000000
	dtCenter               = 0x00000001
	dtVCenter              = 0x00000004
	dtWordBreak            = 0x00000010
	dtSingleLine           = 0x00000020
	dtNoPrefix             = 0x00000800
	smCxScreen             = 0
	smCyScreen             = 1
)

const deltaProgressTitle = "NotDev VPN — Applying Update"

type options struct {
	worker        bool
	workerPath    string
	pid           int
	mode          string
	packagePath   string
	installDir    string
	appExe        string
	product       string
	baseVersion   string
	targetVersion string
	digest        string
	logPath       string
	controlPort   int
	token         string
}

type deltaFile struct {
	Path   string
	SHA256 string
}

type deltaManifest struct {
	SchemaVersion int
	Product       string
	FromVersion   string
	ToVersion     string
	ChangedFiles  []deltaFile
	DeletedFiles  []string
	Files         []deltaFile
}

type journalEntry struct {
	destination string
	backup      string
	existed     bool
}

var logFile *os.File

func main() {
	if err := run(); err != nil {
		logf("ERROR: %v", err)
		if logFile != nil {
			_ = logFile.Close()
			logFile = nil
		}
		showError(err.Error())
		os.Exit(1)
	}
	if logFile != nil {
		_ = logFile.Close()
		logFile = nil
	}
}

func run() error {
	o, err := parseOptions()
	if err != nil {
		return err
	}
	if !o.worker {
		if err := openLog(o.logPath); err != nil {
			return fmt.Errorf("opening updater launcher log: %w", err)
		}
		logf("Updater launcher started; pid=%d mode=%s package=%s", os.Getpid(), o.mode, o.packagePath)
		if err := relaunchWorker(o); err != nil {
			logf("ERROR creating independent updater worker: %v", err)
			_ = logFile.Close()
			logFile = nil
			return fmt.Errorf("creating independent updater worker: %w", err)
		}
		logf("Independent updater worker launched successfully")
		_ = logFile.Close()
		logFile = nil
		return nil
	}
	defer scheduleWorkerCleanup(o.workerPath)
	if err := openLog(o.logPath); err != nil {
		return err
	}
	logf("Updater worker started; pid=%d targetPid=%d mode=%s product=%s base=%s target=%s", os.Getpid(), o.pid, o.mode, o.product, o.baseVersion, o.targetVersion)
	if err := validateOptions(o); err != nil {
		return err
	}
	if err := requestAppShutdown(o); err != nil {
		return fmt.Errorf("requesting graceful application shutdown: %w", err)
	}
	if err := waitForProcessExit(o.pid); err != nil {
		return fmt.Errorf("waiting for NotDev VPN to close: %w", err)
	}
	logf("NotDev VPN process exited; validating downloaded package")
	if err := verifyPackageDigest(o.packagePath, o.digest); err != nil {
		_ = launchApp(o.installDir, o.appExe)
		return err
	}
	if o.mode == "full" {
		if err := launchFullInstaller(o); err != nil {
			_ = launchApp(o.installDir, o.appExe)
			return err
		}
		return nil
	}
	deltaProgressExecutablePath = filepath.Join(o.installDir, o.appExe)
	startDeltaProgressWindow()
	if err := applyDelta(o); err != nil {
		closeDeltaProgressWindow()
		_ = launchApp(o.installDir, o.appExe)
		return err
	}
	return nil
}

func parseOptions() (options, error) {
	var o options
	flag.BoolVar(&o.worker, "worker", false, "internal worker mode")
	flag.StringVar(&o.workerPath, "worker-path", "", "temporary independent worker executable to remove on exit")
	flag.IntVar(&o.pid, "pid", 0, "NotDev VPN process ID")
	flag.StringVar(&o.mode, "mode", "", "delta or full")
	flag.StringVar(&o.packagePath, "package", "", "verified downloaded package")
	flag.StringVar(&o.installDir, "install-dir", "", "application installation directory")
	flag.StringVar(&o.appExe, "app-exe", "", "application executable name")
	flag.StringVar(&o.product, "product", "", "normal or firefox")
	flag.StringVar(&o.baseVersion, "base-version", "", "installed version")
	flag.StringVar(&o.targetVersion, "target-version", "", "target version")
	flag.StringVar(&o.digest, "sha256", "", "expected package SHA-256")
	flag.StringVar(&o.logPath, "log", "", "update log path")
	flag.IntVar(&o.controlPort, "control-port", 0, "local app shutdown IPC port")
	flag.StringVar(&o.token, "token", "", "one-time app shutdown IPC token")
	flag.Parse()
	return o, nil
}

func validateOptions(o options) error {
	if o.pid <= 0 || (o.mode != "delta" && o.mode != "full") || o.packagePath == "" || o.installDir == "" || o.appExe == "" || o.digest == "" || o.logPath == "" || o.controlPort < 1 || o.controlPort > 65535 || len(o.token) != 64 {
		return errors.New("updater arguments are incomplete")
	}
	if o.product != "normal" && o.product != "firefox" {
		return fmt.Errorf("unsupported product %q", o.product)
	}
	if filepath.Base(o.appExe) != o.appExe || strings.ContainsAny(o.appExe, "/\\:") {
		return errors.New("application executable name is invalid")
	}
	if len(o.digest) != 64 {
		return errors.New("package SHA-256 is invalid")
	}
	if _, err := hex.DecodeString(o.digest); err != nil {
		return errors.New("package SHA-256 is invalid")
	}
	if _, err := hex.DecodeString(o.token); err != nil {
		return errors.New("application shutdown token is invalid")
	}
	if _, err := os.Stat(o.packagePath); err != nil {
		return fmt.Errorf("downloaded package is unavailable: %w", err)
	}
	info, err := os.Stat(o.installDir)
	if err != nil || !info.IsDir() {
		return errors.New("application installation directory is unavailable")
	}
	return nil
}

func openLog(path string) error {
	if err := os.MkdirAll(filepath.Dir(path), 0700); err != nil {
		return err
	}
	f, err := os.OpenFile(path, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0600)
	if err != nil {
		return fmt.Errorf("opening updater log: %w", err)
	}
	logFile = f
	return nil
}

func logf(format string, args ...any) {
	line := fmt.Sprintf("[%s] %s\r\n", time.Now().Format(time.RFC3339), fmt.Sprintf(format, args...))
	if logFile != nil {
		_, _ = io.WriteString(logFile, line)
		_ = logFile.Sync()
	}
}

func relaunchWorker(o options) error {
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	tempDir := filepath.Join(os.TempDir(), "NotDevUpdater")
	if err := os.MkdirAll(tempDir, 0700); err != nil {
		return err
	}
	worker, err := os.CreateTemp(tempDir, "updater-*.exe")
	if err != nil {
		return err
	}
	workerPath := worker.Name()
	started := false
	defer func() {
		if !started {
			_ = os.Remove(workerPath)
		}
	}()
	source, err := os.Open(exe)
	if err != nil {
		worker.Close()
		return err
	}
	_, copyErr := io.Copy(worker, source)
	closeSourceErr := source.Close()
	closeWorkerErr := worker.Close()
	if copyErr != nil {
		return copyErr
	}
	if closeSourceErr != nil {
		return closeSourceErr
	}
	if closeWorkerErr != nil {
		return closeWorkerErr
	}
	if err := os.Chmod(workerPath, 0700); err != nil {
		return err
	}
	args := append([]string{"--worker", "--worker-path", workerPath}, os.Args[1:]...)
	cmd := exec.Command(workerPath, args...)
	cmd.SysProcAttr = &syscall.SysProcAttr{CreationFlags: detachedProcess | createNewProcessGroup}
	if err := cmd.Start(); err != nil {
		_ = os.Remove(workerPath)
		return fmt.Errorf("starting independent updater worker: %w", err)
	}
	_ = cmd.Process.Release()
	started = true
	logf("Temporary updater worker started; pid=%d path=%s", cmd.Process.Pid, workerPath)
	return nil
}

// The worker executable is locked by Windows while it runs. A detached PowerShell
// helper waits for this process to exit, then removes only this generated temp copy.
func scheduleWorkerCleanup(workerPath string) {
	if workerPath == "" || !strings.HasPrefix(strings.ToLower(filepath.Base(workerPath)), "updater-") {
		return
	}
	quotedPath := strings.ReplaceAll(workerPath, "'", "''")
	script := fmt.Sprintf(
		"$target = '%s'; $ownerPid = %d; while (Get-Process -Id $ownerPid -ErrorAction SilentlyContinue) { Start-Sleep -Milliseconds 500 }; Remove-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue",
		quotedPath, os.Getpid(),
	)
	cmd := exec.Command("powershell.exe", "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-Command", script)
	cmd.SysProcAttr = &syscall.SysProcAttr{CreationFlags: detachedProcess | createNewProcessGroup}
	if err := cmd.Start(); err != nil {
		logf("WARNING: could not schedule temporary updater cleanup for %s: %v", workerPath, err)
		return
	}
	_ = cmd.Process.Release()
	logf("Scheduled deletion of temporary updater worker after process exit: %s", workerPath)
}

func requestAppShutdown(o options) error {
	address := net.JoinHostPort("127.0.0.1", fmt.Sprint(o.controlPort))
	connection, err := net.DialTimeout("tcp4", address, 15*time.Second)
	if err != nil {
		return fmt.Errorf("connecting to the app's local control channel: %w", err)
	}
	defer connection.Close()
	_ = connection.SetDeadline(time.Now().Add(2 * time.Minute))
	if _, err := fmt.Fprintf(connection, "PREPARE %s\n", o.token); err != nil {
		return fmt.Errorf("sending shutdown request: %w", err)
	}
	reply, err := bufio.NewReader(connection).ReadString('\n')
	if err != nil {
		return fmt.Errorf("waiting for app shutdown approval: %w", err)
	}
	if strings.TrimSpace(reply) != "READY" {
		return errors.New("the application did not approve shutdown; update cancelled")
	}
	logf("Application accepted the updater handoff and completed graceful shutdown")
	return nil
}

func waitForProcessExit(pid int) error {
	handle, err := syscall.OpenProcess(syscall.SYNCHRONIZE, false, uint32(pid))
	if err != nil {
		if errors.Is(err, syscall.Errno(87)) {
			return nil
		}
		return err
	}
	defer syscall.CloseHandle(handle)
	const waitObject0 = 0
	const waitFailed = 0xFFFFFFFF
	for {
		result, waitErr := syscall.WaitForSingleObject(handle, 1000)
		if waitErr != nil {
			return waitErr
		}
		if result == waitObject0 {
			return nil
		}
		if result == waitFailed {
			return syscall.GetLastError()
		}
	}
}

func verifyPackageDigest(path, expected string) error {
	f, err := os.Open(path)
	if err != nil {
		return fmt.Errorf("opening update package: %w", err)
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return fmt.Errorf("hashing update package: %w", err)
	}
	actual := hex.EncodeToString(h.Sum(nil))
	if !strings.EqualFold(actual, expected) {
		return errors.New("downloaded package SHA-256 does not match the release manifest")
	}
	logf("Package SHA-256 verified")
	return nil
}

func launchFullInstaller(o options) error {
	cmd := exec.Command(o.packagePath)
	cmd.Dir = filepath.Dir(o.packagePath)
	cmd.SysProcAttr = &syscall.SysProcAttr{CreationFlags: detachedProcess | createNewProcessGroup}
	if err := cmd.Start(); err != nil {
		return fmt.Errorf("starting the full installer: %w", err)
	}
	pid := cmd.Process.Pid
	_ = cmd.Process.Release()
	logf("Full Windows Setup launched independently; pid=%d. Installation is now controlled by the user.", pid)
	return nil
}

func applyDelta(o options) error {
	reader, err := zip.OpenReader(o.packagePath)
	if err != nil {
		return fmt.Errorf("opening Delta archive: %w", err)
	}
	defer reader.Close()
	entries := make(map[string]*zip.File, len(reader.File))
	for _, entry := range reader.File {
		name := filepath.ToSlash(filepath.Clean(filepath.FromSlash(entry.Name)))
		if name == "." || strings.HasPrefix(name, "../") || strings.HasPrefix(name, "/") || strings.Contains(name, ":") {
			return fmt.Errorf("unsafe path in Delta archive: %q", entry.Name)
		}
		if _, exists := entries[name]; exists {
			return fmt.Errorf("duplicate path in Delta archive: %s", name)
		}
		entries[name] = entry
	}
	manifestEntry := entries["manifest.json"]
	if manifestEntry == nil {
		return errors.New("Delta manifest is missing")
	}
	manifestData, err := readZipEntry(manifestEntry)
	if err != nil {
		return fmt.Errorf("reading Delta manifest: %w", err)
	}
	manifestData = []byte(strings.TrimPrefix(string(manifestData), "\ufeff"))
	var manifest deltaManifest
	if err := json.Unmarshal(manifestData, &manifest); err != nil {
		return fmt.Errorf("parsing Delta manifest: %w", err)
	}
	if manifest.SchemaVersion != 1 || manifest.Product != o.product || manifest.FromVersion != o.baseVersion || manifest.ToVersion != o.targetVersion {
		return errors.New("Delta package does not match the installed product and version")
	}
	if len(manifest.Files) == 0 {
		return errors.New("Delta manifest contains no target files")
	}

	installRoot, err := filepath.Abs(o.installDir)
	if err != nil {
		return err
	}
	changed := make(map[string][]byte, len(manifest.ChangedFiles))
	changedPaths := make(map[string]bool)
	for _, item := range manifest.ChangedFiles {
		rel, dest, err := safeInstallPath(installRoot, item.Path)
		if err != nil {
			return err
		}
		key := strings.ToLower(rel)
		if changedPaths[key] {
			return fmt.Errorf("duplicate changed path: %s", rel)
		}
		changedPaths[key] = true
		payloadName := "payload/" + filepath.ToSlash(rel)
		payload := entries[payloadName]
		if payload == nil {
			return fmt.Errorf("Delta payload is missing: %s", rel)
		}
		data, err := readZipEntry(payload)
		if err != nil {
			return fmt.Errorf("reading Delta payload %s: %w", rel, err)
		}
		if !validDigest(item.SHA256) || !digestMatches(data, item.SHA256) {
			return fmt.Errorf("Delta payload hash mismatch: %s", rel)
		}
		if info, err := os.Lstat(dest); err == nil && info.IsDir() {
			return fmt.Errorf("Delta destination is a directory: %s", rel)
		} else if err != nil && !os.IsNotExist(err) {
			return err
		}
		changed[rel] = data
	}
	deleted := make([]string, 0, len(manifest.DeletedFiles))
	deletedPaths := make(map[string]bool)
	for _, raw := range manifest.DeletedFiles {
		rel, dest, err := safeInstallPath(installRoot, raw)
		if err != nil {
			return err
		}
		key := strings.ToLower(rel)
		if changedPaths[key] || deletedPaths[key] {
			return fmt.Errorf("duplicate or conflicting deleted path: %s", rel)
		}
		deletedPaths[key] = true
		if info, err := os.Lstat(dest); err == nil && info.IsDir() {
			return fmt.Errorf("Delta deletion is a directory: %s", rel)
		} else if err != nil && !os.IsNotExist(err) {
			return err
		}
		deleted = append(deleted, rel)
	}
	targetPaths := make(map[string]bool, len(manifest.Files))
	for _, item := range manifest.Files {
		rel, _, err := safeInstallPath(installRoot, item.Path)
		if err != nil {
			return err
		}
		key := strings.ToLower(rel)
		if targetPaths[key] || !validDigest(item.SHA256) {
			return fmt.Errorf("invalid or duplicate target manifest entry: %s", rel)
		}
		targetPaths[key] = true
	}
	for path := range changedPaths {
		if !targetPaths[path] {
			return fmt.Errorf("changed file is absent from target manifest: %s", path)
		}
	}
	for path := range deletedPaths {
		if targetPaths[path] {
			return fmt.Errorf("deleted file remains in target manifest: %s", path)
		}
	}

	work, err := os.MkdirTemp("", "NotDevDelta-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(work)
	backupRoot := filepath.Join(work, "backup")
	journal := make([]journalEntry, 0, len(changed)+len(deleted))
	for rel := range changed {
		entry, err := backupFile(installRoot, backupRoot, rel)
		if err != nil {
			return err
		}
		journal = append(journal, entry)
	}
	for _, rel := range deleted {
		entry, err := backupFile(installRoot, backupRoot, rel)
		if err != nil {
			return err
		}
		journal = append(journal, entry)
	}
	rollback := func(cause error) error {
		logf("Delta application failed: %v; rolling back %d file operations", cause, len(journal))
		for i := len(journal) - 1; i >= 0; i-- {
			entry := journal[i]
			if entry.existed {
				if err := copyFile(entry.backup, entry.destination); err != nil {
					logf("ROLLBACK ERROR for %s: %v", entry.destination, err)
				}
			} else if err := os.Remove(entry.destination); err != nil && !os.IsNotExist(err) {
				logf("ROLLBACK ERROR removing %s: %v", entry.destination, err)
			}
		}
		return cause
	}
	for rel, data := range changed {
		_, dest, _ := safeInstallPath(installRoot, rel)
		if err := writeAtomic(dest, data); err != nil {
			return rollback(fmt.Errorf("replacing %s: %w", rel, err))
		}
	}
	for _, rel := range deleted {
		_, dest, _ := safeInstallPath(installRoot, rel)
		if err := os.Remove(dest); err != nil && !os.IsNotExist(err) {
			return rollback(fmt.Errorf("deleting %s: %w", rel, err))
		}
	}
	for _, item := range manifest.Files {
		// geo-country.txt is runtime state rewritten by the app (region
		// marker); its content legitimately differs from the shipped hash.
		if strings.EqualFold(filepath.ToSlash(item.Path), "assets/geo-country.txt") {
			continue
		}
		_, dest, _ := safeInstallPath(installRoot, item.Path)
		data, err := os.ReadFile(dest)
		if err != nil || !digestMatches(data, item.SHA256) {
			return rollback(fmt.Errorf("post-update verification failed: %s", item.Path))
		}
	}
	ensureGeoCountryMarker(installRoot)
	for _, rel := range deleted {
		_, dest, _ := safeInstallPath(installRoot, rel)
		if _, err := os.Stat(dest); err == nil || !os.IsNotExist(err) {
			return rollback(fmt.Errorf("deleted file remains after update: %s", rel))
		}
	}
	if err := refreshWindowsShortcuts(installRoot, o.appExe); err != nil {
		logf("WARNING: refreshing NotDev VPN shortcut icons failed: %v", err)
	}
	logf("Delta applied and all %d target files verified", len(manifest.Files))
	closeDeltaProgressWindow()
	if err := launchApp(installRoot, o.appExe); err != nil {
		return rollback(fmt.Errorf("starting updated application: %w", err))
	}
	logf("Updated NotDev VPN started independently")
	return nil
}


// ensureGeoCountryMarker records a valid geo region after a delta update:
// keep an existing valid marker, otherwise default to Iran. A missing or
// "unknown" marker must never fail the update.
func ensureGeoCountryMarker(installRoot string) {
	path := filepath.Join(installRoot, "assets", "geo-country.txt")
	if data, err := os.ReadFile(path); err == nil {
		switch strings.ToLower(strings.TrimSpace(string(data))) {
		case "iran", "china", "russia":
			return
		}
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		logf("WARNING: creating assets directory for geo-country.txt failed: %v", err)
		return
	}
	if err := os.WriteFile(path, []byte("iran\n"), 0o644); err != nil {
		logf("WARNING: writing geo-country.txt failed: %v", err)
	}
}

func refreshWindowsShortcuts(installRoot, appExe string) error {
	const script = `param(
  [Parameter(Mandatory = $true)][string]$InstallDir,
  [Parameter(Mandatory = $true)][string]$AppExe
)
$ErrorActionPreference = 'Stop'
$target = [IO.Path]::GetFullPath((Join-Path $InstallDir $AppExe))
$icon = Join-Path $InstallDir 'app_icon.ico'
if (!(Test-Path -LiteralPath $icon -PathType Leaf)) {
  throw "Updated NotDev icon is missing: $icon"
}
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class NotDevShellNotify {
  [DllImport("shell32.dll", EntryPoint = "SHChangeNotify", CharSet = CharSet.Unicode)]
  public static extern void SHChangeNotifyPath(uint eventId, uint flags, string item1, IntPtr item2);
  [DllImport("shell32.dll", EntryPoint = "SHChangeNotify")]
  public static extern void SHChangeNotifyAll(uint eventId, uint flags, IntPtr item1, IntPtr item2);
  public static void RefreshPath(string path) {
    SHChangeNotifyPath(0x00002000, 0x0005, path, IntPtr.Zero);
  }
  public static void RefreshAll() {
    SHChangeNotifyAll(0x08000000, 0, IntPtr.Zero, IntPtr.Zero);
  }
}
'@
$shell = New-Object -ComObject WScript.Shell
$roots = @(
  [Environment]::GetFolderPath('DesktopDirectory'),
  [Environment]::GetFolderPath('Programs')
) | Where-Object { ![string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique
$updated = 0
foreach ($root in $roots) {
  if (!(Test-Path -LiteralPath $root -PathType Container)) { continue }
  Get-ChildItem -LiteralPath $root -Filter '*.lnk' -File -Recurse -ErrorAction SilentlyContinue |
    ForEach-Object {
      try {
        $shortcut = $shell.CreateShortcut($_.FullName)
        if (![string]::IsNullOrWhiteSpace($shortcut.TargetPath) -and
            [IO.Path]::GetFullPath($shortcut.TargetPath) -ieq $target) {
          $shortcut.IconLocation = "$icon,0"
          $shortcut.Save()
          [NotDevShellNotify]::RefreshPath($_.FullName)
          $updated++
        }
      } catch {
        Write-Warning "Could not refresh shortcut $($_.FullName): $_"
      }
    }
}
[NotDevShellNotify]::RefreshAll()
Write-Output "Refreshed $updated NotDev VPN shortcut(s) and notified the Windows shell."
`
	temp, err := os.CreateTemp("", "notdev-shortcuts-*.ps1")
	if err != nil {
		return fmt.Errorf("creating shortcut refresh script: %w", err)
	}
	path := temp.Name()
	defer os.Remove(path)
	if _, err := temp.WriteString(script); err != nil {
		_ = temp.Close()
		return fmt.Errorf("writing shortcut refresh script: %w", err)
	}
	if err := temp.Close(); err != nil {
		return fmt.Errorf("closing shortcut refresh script: %w", err)
	}
	cmd := exec.Command("powershell.exe", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", path, installRoot, appExe)
	output, err := cmd.CombinedOutput()
	if err != nil {
		return fmt.Errorf("PowerShell shortcut refresh failed: %w: %s", err, strings.TrimSpace(string(output)))
	}
	logf("%s", strings.TrimSpace(string(output)))
	return nil
}

func safeInstallPath(root, relative string) (string, string, error) {
	normalizedPath := strings.ReplaceAll(relative, "\\", "/")
	if strings.TrimSpace(relative) == "" || strings.HasPrefix(normalizedPath, "/") || filepath.IsAbs(relative) || strings.Contains(relative, ":") || strings.ContainsRune(relative, 0) {
		return "", "", fmt.Errorf("unsafe Delta path: %q", relative)
	}
	rel := filepath.Clean(filepath.FromSlash(relative))
	if rel == "." || rel == ".." || strings.HasPrefix(rel, ".."+string(filepath.Separator)) {
		return "", "", fmt.Errorf("unsafe Delta path: %q", relative)
	}
	full := filepath.Join(root, rel)
	abs, err := filepath.Abs(full)
	if err != nil {
		return "", "", err
	}
	prefix := strings.TrimRight(root, string(filepath.Separator)) + string(filepath.Separator)
	if !strings.HasPrefix(strings.ToLower(abs), strings.ToLower(prefix)) {
		return "", "", fmt.Errorf("Delta path escapes installation directory: %s", relative)
	}
	current := root
	for _, part := range strings.Split(rel, string(filepath.Separator)) {
		current = filepath.Join(current, part)
		if info, statErr := os.Lstat(current); statErr == nil && info.Mode()&os.ModeSymlink != 0 {
			return "", "", fmt.Errorf("Delta path traverses a symbolic link: %s", relative)
		} else if statErr != nil && !os.IsNotExist(statErr) {
			return "", "", statErr
		}
	}
	return rel, abs, nil
}

func backupFile(root, backupRoot, relative string) (journalEntry, error) {
	_, dest, err := safeInstallPath(root, relative)
	if err != nil {
		return journalEntry{}, err
	}
	entry := journalEntry{destination: dest}
	info, err := os.Lstat(dest)
	if os.IsNotExist(err) {
		return entry, nil
	}
	if err != nil {
		return entry, err
	}
	if info.IsDir() {
		return entry, fmt.Errorf("cannot back up directory: %s", relative)
	}
	entry.existed = true
	entry.backup = filepath.Join(backupRoot, filepath.FromSlash(relative))
	if err := copyFile(dest, entry.backup); err != nil {
		return entry, err
	}
	return entry, nil
}

func writeAtomic(path string, data []byte) error {
	if err := os.MkdirAll(filepath.Dir(path), 0755); err != nil {
		return err
	}
	temp, err := os.CreateTemp(filepath.Dir(path), ".notdev-update-*.tmp")
	if err != nil {
		return err
	}
	tempName := temp.Name()
	defer os.Remove(tempName)
	if _, err := temp.Write(data); err != nil {
		temp.Close()
		return err
	}
	if err := temp.Sync(); err != nil {
		temp.Close()
		return err
	}
	if err := temp.Close(); err != nil {
		return err
	}
	if err := os.Remove(path); err != nil && !os.IsNotExist(err) {
		return err
	}
	return os.Rename(tempName, path)
}

func copyFile(source, destination string) error {
	data, err := os.ReadFile(source)
	if err != nil {
		return err
	}
	return writeAtomic(destination, data)
}

func readZipEntry(entry *zip.File) ([]byte, error) {
	if entry.FileInfo().IsDir() || entry.Mode()&os.ModeSymlink != 0 {
		return nil, errors.New("archive entry is not a regular file")
	}
	r, err := entry.Open()
	if err != nil {
		return nil, err
	}
	defer r.Close()
	return io.ReadAll(io.LimitReader(r, 1<<31))
}

func validDigest(value string) bool {
	if len(value) != 64 {
		return false
	}
	_, err := hex.DecodeString(value)
	return err == nil
}

func digestMatches(data []byte, expected string) bool {
	sum := sha256.Sum256(data)
	return strings.EqualFold(hex.EncodeToString(sum[:]), expected)
}

func launchApp(directory, executable string) error {
	path := filepath.Join(directory, executable)
	cmd := exec.Command(path)
	cmd.Dir = directory
	cmd.SysProcAttr = &syscall.SysProcAttr{CreationFlags: detachedProcess | createNewProcessGroup}
	if err := cmd.Start(); err != nil {
		return err
	}
	pid := cmd.Process.Pid
	_ = cmd.Process.Release()
	logf("Application process created independently; pid=%d", pid)
	return nil
}

type winRect struct {
	Left, Top, Right, Bottom int32
}

type winPaintStruct struct {
	Hdc syscall.Handle
	Erase int32
	Paint winRect
	Restore int32
	IncUpdate int32
	Reserved [32]byte
}

type winMsg struct {
	Hwnd syscall.Handle
	Message uint32
	WParam uintptr
	LParam uintptr
	Time uint32
	Pt struct{ X, Y int32 }
	LPrivate uint32
}

type winClassEx struct {
	Size uint32
	Style uint32
	WndProc uintptr
	ClsExtra int32
	WndExtra int32
	Instance syscall.Handle
	Icon syscall.Handle
	Cursor syscall.Handle
	Background syscall.Handle
	MenuName *uint16
	ClassName *uint16
	IconSmall syscall.Handle
}

var (
	deltaWindowMu sync.Mutex
	deltaProgressWindow syscall.Handle
	deltaProgressPhase uint32
	deltaProgressClass = mustUTF16("NotDevVpnDeltaProgressWindow")
	deltaProgressWndProc = syscall.NewCallback(deltaProgressWindowProc)
	deltaProgressExecutablePath string
	deltaProgressIcon syscall.Handle
	deltaProgressSmallIcon syscall.Handle
	deltaProgressDpi uint32 = 96
)

func startDeltaProgressWindow() {
	ready := make(chan struct{})
	go runDeltaProgressWindow(ready)
	select {
	case <-ready:
	case <-time.After(3 * time.Second):
		logf("Timed out while opening the updater progress window")
	}
}

func runDeltaProgressWindow(ready chan<- struct{}) {
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()

	user32 := syscall.NewLazyDLL("user32.dll")
	kernel32 := syscall.NewLazyDLL("kernel32.dll")
	getModule := kernel32.NewProc("GetModuleHandleW")
	registerClass := user32.NewProc("RegisterClassExW")
	createWindow := user32.NewProc("CreateWindowExW")
	showWindow := user32.NewProc("ShowWindow")
	updateWindow := user32.NewProc("UpdateWindow")
	getMessage := user32.NewProc("GetMessageW")
	translateMessage := user32.NewProc("TranslateMessage")
	dispatchMessage := user32.NewProc("DispatchMessageW")
	dwm := syscall.NewLazyDLL("dwmapi.dll").NewProc("DwmSetWindowAttribute")

	// The updater is a separate process, so opt into physical-pixel DPI handling
	// before creating any windows. Scale the entire layout to match Windows display
	// scaling instead of allowing text and artwork to be clipped or misaligned.
	_, _, _ = user32.NewProc("SetProcessDpiAwarenessContext").Call(^uintptr(3)) // PER_MONITOR_AWARE_V2
	if dpi, _, _ := user32.NewProc("GetDpiForSystem").Call(); dpi >= 96 && dpi <= 768 {
		deltaProgressDpi = uint32(dpi)
	}

	instance, _, _ := getModule.Call(0)
	appPath := mustUTF16(deltaProgressExecutablePath)
	var largeIcon, smallIcon syscall.Handle
	iconCount, _, _ := syscall.NewLazyDLL("shell32.dll").NewProc("ExtractIconExW").Call(
		uintptr(unsafe.Pointer(appPath)),
		0,
		uintptr(unsafe.Pointer(&largeIcon)),
		uintptr(unsafe.Pointer(&smallIcon)),
		1,
	)
	if iconCount == 0 {
		logf("Could not extract the NotDev icon from the installed application: %s", deltaProgressExecutablePath)
	} else {
		deltaProgressIcon = largeIcon
		deltaProgressSmallIcon = smallIcon
		if deltaProgressIcon == 0 {
			deltaProgressIcon = deltaProgressSmallIcon
			deltaProgressSmallIcon = 0
		}
	}
	class := winClassEx{
		Size: uint32(unsafe.Sizeof(winClassEx{})),
		WndProc: deltaProgressWndProc,
		Instance: syscall.Handle(instance),
		Icon: deltaProgressIcon,
		IconSmall: deltaProgressSmallIcon,
		ClassName: deltaProgressClass,
	}
	if atom, _, err := registerClass.Call(uintptr(unsafe.Pointer(&class))); atom == 0 && err != syscall.Errno(1410) {
		logf("Could not register updater progress window class: %v", err)
		close(ready)
		return
	}

	width, height := int(deltaScale(640)), int(deltaScale(350))
	var workArea winRect
	workAreaResult, _, _ := user32.NewProc("SystemParametersInfoW").Call(
		0x0030, 0, uintptr(unsafe.Pointer(&workArea)), 0, // SPI_GETWORKAREA
	)
	if workAreaResult == 0 || workArea.Right <= workArea.Left || workArea.Bottom <= workArea.Top {
		screenW, _, _ := user32.NewProc("GetSystemMetrics").Call(smCxScreen)
		screenH, _, _ := user32.NewProc("GetSystemMetrics").Call(smCyScreen)
		workArea = winRect{0, 0, int32(screenW), int32(screenH)}
	}
	x := int(workArea.Left) + (int(workArea.Right-workArea.Left)-width)/2
	y := int(workArea.Top) + (int(workArea.Bottom-workArea.Top)-height)/2
	if x < int(workArea.Left) { x = int(workArea.Left) }
	if y < int(workArea.Top) { y = int(workArea.Top) }
	title := mustUTF16(deltaProgressTitle)
	hwnd, _, err := createWindow.Call(
		0,
		uintptr(unsafe.Pointer(deltaProgressClass)),
		uintptr(unsafe.Pointer(title)),
		wsCaption|wsSysMenu|wsVisible,
		uintptr(x), uintptr(y), uintptr(width), uintptr(height),
		0, 0, instance, 0,
	)
	if hwnd == 0 {
		logf("Could not create updater progress window: %v", err)
		close(ready)
		return
	}
	deltaWindowMu.Lock()
	deltaProgressWindow = syscall.Handle(hwnd)
	deltaWindowMu.Unlock()

	dark := int32(1)
	_, _, _ = dwm.Call(hwnd, 20, uintptr(unsafe.Pointer(&dark)), unsafe.Sizeof(dark))
	_, _, _ = showWindow.Call(hwnd, 5)
	_, _, _ = updateWindow.Call(hwnd)
	close(ready)

	var message winMsg
	for {
		result, _, _ := getMessage.Call(uintptr(unsafe.Pointer(&message)), 0, 0, 0)
		if int32(result) <= 0 {
			break
		}
		_, _, _ = translateMessage.Call(uintptr(unsafe.Pointer(&message)))
		_, _, _ = dispatchMessage.Call(uintptr(unsafe.Pointer(&message)))
	}
	deltaWindowMu.Lock()
	if deltaProgressWindow == syscall.Handle(hwnd) {
		deltaProgressWindow = 0
	}
	deltaWindowMu.Unlock()
	destroyIcon := user32.NewProc("DestroyIcon")
	large, small := deltaProgressIcon, deltaProgressSmallIcon
	if large != 0 {
		_, _, _ = destroyIcon.Call(uintptr(large))
	}
	if small != 0 && small != large {
		_, _, _ = destroyIcon.Call(uintptr(small))
	}
	deltaProgressIcon, deltaProgressSmallIcon = 0, 0
}

func deltaScale(value int) int32 {
	dpi := deltaProgressDpi
	if dpi == 0 { dpi = 96 }
	return int32((int64(value)*int64(dpi) + 48) / 96)
}

func deltaProgressWindowProc(hwnd uintptr, message, wParam, lParam uintptr) uintptr {
	user32 := syscall.NewLazyDLL("user32.dll")
	switch message {
	case uintptr(wmEraseBkgnd):
		return 1
	case uintptr(wmPaint):
		paintDeltaProgressWindow(hwnd)
		return 0
	case uintptr(wmClose):
		// The update is in progress. Do not let an accidental close interrupt its UI.
		return 0
	case uintptr(wmUpdaterClose):
		_, _, _ = user32.NewProc("DestroyWindow").Call(hwnd)
		return 0
	case uintptr(wmDestroy):
		_, _, _ = user32.NewProc("PostQuitMessage").Call(0)
		return 0
	}
	result, _, _ := user32.NewProc("DefWindowProcW").Call(hwnd, message, wParam, lParam)
	return result
}

func paintDeltaProgressWindow(hwnd uintptr) {
	user32 := syscall.NewLazyDLL("user32.dll")
	gdi32 := syscall.NewLazyDLL("gdi32.dll")
	beginPaint := user32.NewProc("BeginPaint")
	endPaint := user32.NewProc("EndPaint")
	getClientRect := user32.NewProc("GetClientRect")
	fillRect := user32.NewProc("FillRect")
	createBrush := gdi32.NewProc("CreateSolidBrush")
	deleteObject := gdi32.NewProc("DeleteObject")
	setTextColor := gdi32.NewProc("SetTextColor")
	setBkMode := gdi32.NewProc("SetBkMode")
	createFont := gdi32.NewProc("CreateFontW")
	selectObject := gdi32.NewProc("SelectObject")
	drawText := user32.NewProc("DrawTextW")
	roundRect := gdi32.NewProc("RoundRect")
	drawIconEx := user32.NewProc("DrawIconEx")

	var ps winPaintStruct
	hdc, _, _ := beginPaint.Call(hwnd, uintptr(unsafe.Pointer(&ps)))
	if hdc == 0 {
		return
	}
	defer endPaint.Call(hwnd, uintptr(unsafe.Pointer(&ps)))
	var client winRect
	_, _, _ = getClientRect.Call(hwnd, uintptr(unsafe.Pointer(&client)))
	bg, _, _ := createBrush.Call(uintptr(colorRef(16, 20, 30)))
	fillRect.Call(hdc, uintptr(unsafe.Pointer(&client)), bg)
	deleteObject.Call(bg)
	_, _, _ = setBkMode.Call(hdc, 1)

	scaledRect := func(left, top, right, bottom int) winRect {
		return winRect{deltaScale(left), deltaScale(top), deltaScale(right), deltaScale(bottom)}
	}
	drawBox := func(rect winRect, fill, border uint32, radius int) {
		brush, _, _ := createBrush.Call(uintptr(fill))
		pen, _, _ := gdi32.NewProc("CreatePen").Call(0, uintptr(deltaScale(1)), uintptr(border))
		oldBrush, _, _ := selectObject.Call(hdc, brush)
		oldPen, _, _ := selectObject.Call(hdc, pen)
		roundRect.Call(hdc, uintptr(rect.Left), uintptr(rect.Top), uintptr(rect.Right), uintptr(rect.Bottom), uintptr(deltaScale(radius)), uintptr(deltaScale(radius)))
		selectObject.Call(hdc, oldPen)
		selectObject.Call(hdc, oldBrush)
		deleteObject.Call(pen)
		deleteObject.Call(brush)
	}
	draw := func(text string, rect winRect, color uint32, size int, weight int32, flags uint32) {
		ptr := mustUTF16(text)
		face := mustUTF16("Segoe UI")
		fontHeight := deltaScale(size)
		font, _, _ := createFont.Call(
			uintptr(uint32(-fontHeight)), 0, 0, 0, uintptr(weight),
			0, 0, 0, 1, 0, 0, 5, 0,
			uintptr(unsafe.Pointer(face)),
		)
		oldFont, _, _ := selectObject.Call(hdc, font)
		_, _, _ = setTextColor.Call(hdc, uintptr(color))
		_, _, _ = drawText.Call(hdc, uintptr(unsafe.Pointer(ptr)), ^uintptr(0), uintptr(unsafe.Pointer(&rect)), uintptr(flags|dtNoPrefix))
		selectObject.Call(hdc, oldFont)
		deleteObject.Call(font)
	}

	if deltaProgressIcon != 0 {
		_, _, _ = drawIconEx.Call(
			hdc, uintptr(deltaScale(36)), uintptr(deltaScale(34)),
			uintptr(deltaProgressIcon), uintptr(deltaScale(48)), uintptr(deltaScale(48)),
			0, 0, 0x0003,
		)
	} else {
		drawBox(scaledRect(36, 34, 84, 82), colorRef(22, 65, 55), colorRef(35, 155, 112), 12)
		draw("↻", scaledRect(36, 34, 84, 82), colorRef(100, 235, 180), 25, 600, dtCenter|dtVCenter|dtSingleLine)
	}
	// The icon and heading share the same vertical center; body copy and status
	// messages use separate, consistently spaced rows.
	draw("Applying your update", winRect{
		deltaScale(100), deltaScale(32), client.Right - deltaScale(32), deltaScale(84),
	}, colorRef(244, 247, 252), 21, 600, dtLeft|dtVCenter|dtSingleLine)
	draw(
		"NotDev VPN is installing the update. This window will close automatically when the update is complete.",
		winRect{deltaScale(100), deltaScale(91), client.Right - deltaScale(36), deltaScale(158)},
		colorRef(177, 188, 204), 14, 400, dtLeft|dtWordBreak,
	)
	drawBox(winRect{deltaScale(36), deltaScale(188), client.Right - deltaScale(36), deltaScale(190)}, colorRef(47, 57, 72), colorRef(47, 57, 72), 1)
	draw("Please wait — do not shut down your PC.", winRect{
		deltaScale(36), deltaScale(214), client.Right - deltaScale(36), deltaScale(248),
	}, colorRef(222, 229, 239), 15, 600, dtCenter|dtVCenter|dtSingleLine)
	draw("Your settings and saved data will be kept.", winRect{
		deltaScale(36), deltaScale(264), client.Right - deltaScale(36), deltaScale(292),
	}, colorRef(137, 151, 170), 13, 400, dtCenter|dtVCenter|dtSingleLine)
}

func colorRef(red, green, blue byte) uint32 {
	return uint32(red) | uint32(green)<<8 | uint32(blue)<<16
}

func closeDeltaProgressWindow() {
	deltaWindowMu.Lock()
	hwnd := deltaProgressWindow
	deltaWindowMu.Unlock()
	if hwnd == 0 {
		return
	}
	post := syscall.NewLazyDLL("user32.dll").NewProc("PostMessageW")
	_, _, _ = post.Call(uintptr(hwnd), wmUpdaterClose, 0, 0)
	for i := 0; i < 40; i++ {
		deltaWindowMu.Lock()
		closed := deltaProgressWindow == 0
		deltaWindowMu.Unlock()
		if closed { return }
		time.Sleep(50 * time.Millisecond)
	}
}

func mustUTF16(value string) *uint16 {
	ptr, _ := syscall.UTF16PtrFromString(value)
	return ptr
}
func showError(message string) {
	text, _ := syscall.UTF16PtrFromString("NotDev VPN could not complete the update.\n\n" + message)
	title, _ := syscall.UTF16PtrFromString("NotDev VPN Updater")
	proc := syscall.NewLazyDLL("user32.dll").NewProc("MessageBoxW")
	_, _, _ = proc.Call(0, uintptr(unsafe.Pointer(text)), uintptr(unsafe.Pointer(title)), 0x10|0x1000)
}
