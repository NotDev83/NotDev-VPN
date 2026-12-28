//go:build windows || linux || darwin

package main

import (
	"bufio"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

type psiphonRuntime struct {
	cmd   *exec.Cmd
	stdin io.WriteCloser
	wait  chan error
	log   *os.File
	mu    sync.Mutex
}

var (
	psiphonMu   sync.Mutex
	psiphonProc *psiphonRuntime
)

func startPsiphon(root string, req request, cancel <-chan struct{}) error {
	stopPsiphon()
	exe := filepath.Join(root, "NotDev-Psiphon"+exeSuffix)
	if _, err := os.Stat(exe); err != nil {
		return fmt.Errorf("Psiphon executable missing: %w", err)
	}
	raw, err := os.ReadFile(filepath.Join(root, "psiphon_config.json"))
	if err != nil {
		return fmt.Errorf("read Psiphon config: %w", err)
	}
	var config map[string]any
	if err := json.Unmarshal(raw, &config); err != nil {
		return fmt.Errorf("parse Psiphon config: %w", err)
	}

	dataDir := filepath.Join(desktopDataDir(root), "data", "psiphon")
	if err := os.MkdirAll(dataDir, 0700); err != nil {
		return fmt.Errorf("create Psiphon data directory: %w", err)
	}
	config["DataRootDirectory"] = dataDir
	config["EgressRegion"] = req.ExitRegion
	if !req.ExitDirect {
		config["UpstreamProxyURL"] = "socks5://127.0.0.1:10828"
	}
	config["NotDevSocksListen"] = "127.0.0.1:10829"
	config["NotDevDnsListen"] = "127.0.0.1:10830"
	if strings.TrimSpace(req.PsiphonConfig) != "" {
		var extra map[string]any
		if err := json.Unmarshal([]byte(req.PsiphonConfig), &extra); err != nil {
			return fmt.Errorf("parse Psiphon mode settings: %w", err)
		}
		for k, v := range extra {
			config[k] = v
		}
	}
	encoded, err := json.Marshal(config)
	if err != nil {
		return err
	}
	configFile := filepath.Join(dataDir, "config.json")
	if err := os.WriteFile(configFile, encoded, 0600); err != nil {
		return fmt.Errorf("write Psiphon config: %w", err)
	}

	logFile, err := os.OpenFile(filepath.Join(desktopDataDir(root), "psiphon.log"), os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0600)
	if err != nil {
		return fmt.Errorf("open Psiphon log: %w", err)
	}
	cmd := exec.Command(exe, "-config", configFile)
	prepareChildProcess(cmd)
	cmd.Dir = dataDir
	stdin, err := cmd.StdinPipe()
	if err != nil {
		logFile.Close()
		return err
	}
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		logFile.Close()
		return err
	}
	stderr, err := cmd.StderrPipe()
	if err != nil {
		logFile.Close()
		return err
	}
	if err := cmd.Start(); err != nil {
		logFile.Close()
		return fmt.Errorf("launch Psiphon: %w", err)
	}

	runtime := &psiphonRuntime{cmd: cmd, stdin: stdin, wait: make(chan error, 1), log: logFile}
	psiphonMu.Lock()
	psiphonProc = runtime
	psiphonMu.Unlock()

	ready := make(chan error, 1)
	var readyOnce sync.Once
	signalReady := func(err error) { readyOnce.Do(func() { ready <- err }) }
	stdoutDone := make(chan struct{})
	stderrDone := make(chan struct{})
	failedAttempts := 0
	connected := false
	lost := false
	go func() {
		defer close(stdoutDone)
		scanner := bufio.NewScanner(stdout)
		scanner.Buffer(make([]byte, 4096), 4*1024*1024)
		for scanner.Scan() {
			line := scanner.Text()
			runtime.mu.Lock()
			_, _ = fmt.Fprintln(runtime.log, line)
			runtime.mu.Unlock()
			var notice struct {
				Event      string         `json:"event"`
				Message    string         `json:"message"`
				NoticeType string         `json:"noticeType"`
				Data       map[string]any `json:"data"`
			}
			if json.Unmarshal([]byte(line), &notice) == nil {
				switch notice.Event {
				case "ready":
					connected = true
					signalReady(nil)
					writeState("Psiphon · Connected")
				case "error":
					signalReady(errors.New(notice.Message))
				}
				if notice.NoticeType == "Tunnels" {
					count, _ := notice.Data["count"].(float64)
					if count > 0 {
						if lost {
							writeState("Psiphon · Reconnected")
						}
						connected = true
						lost = false
					} else if connected && !lost {
						lost = true
						writeState("Psiphon · Reconnecting…")
					}
				}
			}
			if !connected && strings.Contains(line, `"message":"failed to connect to `) {
				failedAttempts++
				writeState(fmt.Sprintf("Psiphon · %d server attempts failed", failedAttempts))
			}
		}
		if err := scanner.Err(); err != nil {
			signalReady(fmt.Errorf("read Psiphon output: %w", err))
		}
	}()
	go func() {
		defer close(stderrDone)
		scanner := bufio.NewScanner(stderr)
		scanner.Buffer(make([]byte, 4096), 4*1024*1024)
		for scanner.Scan() {
			runtime.mu.Lock()
			_, _ = fmt.Fprintln(runtime.log, "[stderr] "+scanner.Text())
			runtime.mu.Unlock()
		}
	}()
	go func() {
		<-stdoutDone
		<-stderrDone
		runtime.wait <- cmd.Wait()
	}()

	select {
	case <-cancel:
		stopPsiphon()
		return errors.New("connection attempt canceled")
	case err := <-ready:
		if err != nil {
			stopPsiphon()
			return err
		}
		return nil
	case err := <-runtime.wait:
		clearPsiphonRuntime(runtime)
		runtime.log.Close()
		if err == nil {
			err = errors.New("process exited before the first tunnel was ready")
		}
		return fmt.Errorf("Psiphon exited before ready: %w", err)
	case <-time.After(15 * time.Minute):
		stopPsiphon()
		return errors.New("Psiphon did not establish a tunnel within 15 minutes")
	}
}

func clearPsiphonRuntime(p *psiphonRuntime) {
	psiphonMu.Lock()
	if psiphonProc == p {
		psiphonProc = nil
	}
	psiphonMu.Unlock()
}

func stopPsiphon() {
	psiphonMu.Lock()
	p := psiphonProc
	psiphonProc = nil
	psiphonMu.Unlock()
	if p == nil {
		return
	}
	_ = p.stdin.Close()
	select {
	case <-p.wait:
	case <-time.After(900 * time.Millisecond):
		killProcessTree(p.cmd)
		select {
		case <-p.wait:
		case <-time.After(900 * time.Millisecond):
			_ = p.cmd.Process.Kill()
			select {
			case <-p.wait:
			case <-time.After(900 * time.Millisecond):
			}
		}
	}
	p.mu.Lock()
	_ = p.log.Close()
	p.mu.Unlock()
}
