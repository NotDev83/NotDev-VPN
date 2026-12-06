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
	"strings"
	"syscall"
	"time"
	"unsafe"
)

const (
	detachedProcess       = 0x00000008
	createNewProcessGroup = 0x00000200
	wmClose               = 0x0010
)

const deltaProgressTitle = "NotDev VPN — Applying Update"

type options struct {
	worker        bool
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
		showError(err.Error())
		os.Exit(1)
	}
}

func run() error {
	o, err := parseOptions()
	if err != nil {
		return err
	}
	if !o.worker {
		if err := relaunchWorker(o); err != nil {
			return fmt.Errorf("creating independent updater worker: %w", err)
		}
		return nil
	}
	if err := openLog(o.logPath); err != nil {
		return err
	}
	defer logFile.Close()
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
	args := append([]string{"--worker"}, os.Args[1:]...)
	cmd := exec.Command(workerPath, args...)
	cmd.SysProcAttr = &syscall.SysProcAttr{CreationFlags: detachedProcess | createNewProcessGroup}
	if err := cmd.Start(); err != nil {
		_ = os.Remove(workerPath)
		return fmt.Errorf("starting independent updater worker: %w", err)
	}
	_ = cmd.Process.Release()
	return nil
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
		_, dest, _ := safeInstallPath(installRoot, item.Path)
		data, err := os.ReadFile(dest)
		if err != nil || !digestMatches(data, item.SHA256) {
			return rollback(fmt.Errorf("post-update verification failed: %s", item.Path))
		}
	}
	for _, rel := range deleted {
		_, dest, _ := safeInstallPath(installRoot, rel)
		if _, err := os.Stat(dest); err == nil || !os.IsNotExist(err) {
			return rollback(fmt.Errorf("deleted file remains after update: %s", rel))
		}
	}
	logf("Delta applied and all %d target files verified", len(manifest.Files))
	closeDeltaProgressWindow()
	if err := launchApp(installRoot, o.appExe); err != nil {
		return rollback(fmt.Errorf("starting updated application: %w", err))
	}
	logf("Updated NotDev VPN started independently")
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

func startDeltaProgressWindow() {
	go func() {
		message, _ := syscall.UTF16PtrFromString("The update is being performed in the background.\nThe application will restart automatically when complete.\n\nPlease wait.")
		title, _ := syscall.UTF16PtrFromString(deltaProgressTitle)
		proc := syscall.NewLazyDLL("user32.dll").NewProc("MessageBoxW")
		_, _, _ = proc.Call(0, uintptr(unsafe.Pointer(message)), uintptr(unsafe.Pointer(title)), 0x40|0x1000|0x40000)
	}()
	// Wait briefly for the standalone progress window to become visible.
	find := syscall.NewLazyDLL("user32.dll").NewProc("FindWindowW")
	title := mustUTF16(deltaProgressTitle)
	for i := 0; i < 40; i++ {
		window, _, _ := find.Call(0, uintptr(unsafe.Pointer(title)))
		if window != 0 { return }
		time.Sleep(50 * time.Millisecond)
	}
}

func closeDeltaProgressWindow() {
	title := mustUTF16(deltaProgressTitle)
	find := syscall.NewLazyDLL("user32.dll").NewProc("FindWindowW")
	post := syscall.NewLazyDLL("user32.dll").NewProc("PostMessageW")
	for i := 0; i < 40; i++ {
		window, _, _ := find.Call(0, uintptr(unsafe.Pointer(title)))
		if window != 0 {
			_, _, _ = post.Call(window, wmClose, 0, 0)
			return
		}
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
