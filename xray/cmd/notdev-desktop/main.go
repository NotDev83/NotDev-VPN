//go:build windows || linux || darwin

// notdev-desktop is the desktop process host for NotDev's existing Xray configuration.
// Firefox VPN runs as a separate local SOCKS5 core; Xray retains the app's TUN and route lifecycle.
package main

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"

	"notdev/xray"
	"notdev/xray/snispoof"
)

type request struct {
	Outbounds []xray.OutboundProbe `json:"outbounds,omitempty"`

	Command                  string            `json:"command"`
	URL                      string            `json:"url,omitempty"`
	Config                   string            `json:"config,omitempty"`
	Mode                     string            `json:"mode,omitempty"`
	DNS                      string            `json:"dns,omitempty"`
	VerifyConnection         bool              `json:"verifyConnection,omitempty"`
	BrowserDialer            bool              `json:"browserDialer,omitempty"`
	Exit                     string            `json:"exit,omitempty"`
	ExitDirect               bool              `json:"exitDirect,omitempty"`
	ExitRegion               string            `json:"exitRegion,omitempty"`
	PsiphonConfig            string            `json:"psiphonConfig,omitempty"`
	TorBridge                string            `json:"torBridge,omitempty"`
	TorCustomBridges         []string          `json:"torCustomBridges,omitempty"`
	TorBridgeLine            string            `json:"torBridgeLine,omitempty"`
	AetherConfigDir          string            `json:"aetherConfigDir,omitempty"`
	AetherUpstreamConfig     string            `json:"aetherUpstreamConfig,omitempty"`
	AetherUpstreamPort       int               `json:"aetherUpstreamPort,omitempty"`
	AetherUpstream           string            `json:"aetherUpstream,omitempty"`
	AetherProtocol           string            `json:"aetherProtocol,omitempty"`
	AetherOutputCount        int               `json:"aetherOutputCount,omitempty"`
	AetherScanTimeoutSeconds int               `json:"aetherScanTimeoutSeconds,omitempty"`
	AetherEnvironment        map[string]string `json:"aetherEnvironment,omitempty"`
	SSHConfig                string            `json:"sshConfig,omitempty"`
	FirefoxVPN               bool              `json:"firefoxVpn,omitempty"`
	FirefoxAction            string            `json:"firefoxAction,omitempty"`
	FirefoxData              string            `json:"firefoxData,omitempty"`
	SniSpoof                 *snispoof.Config  `json:"sniSpoof,omitempty"`
}

type response struct {
	Pings []xray.OutboundProbeResult `json:"pings,omitempty"`

	OK              bool            `json:"ok"`
	Event           string          `json:"event,omitempty"`
	Detail          string          `json:"detail,omitempty"`
	Error           string          `json:"error,omitempty"`
	Running         bool            `json:"running,omitempty"`
	Delay           int64           `json:"delay,omitempty"`
	Traffic         string          `json:"traffic,omitempty"`
	Xray            string          `json:"xray,omitempty"`
	DNS             string          `json:"dns,omitempty"`
	Psiphon         string          `json:"psiphon,omitempty"`
	Tor             string          `json:"tor,omitempty"`
	AetherEndpoints []string        `json:"aetherEndpoints,omitempty"`
	AetherResults   []aetherScanHit `json:"aetherResults,omitempty"`
	Fingerprint     string          `json:"fingerprint,omitempty"`
	Firefox         string          `json:"firefox,omitempty"`
	FirefoxCore     string          `json:"firefoxCore,omitempty"`
}

func startController(controller *xray.Controller, req request) error {
	address := ""
	if req.BrowserDialer {
		address = "127.0.0.1:10832"
	}
	xray.SetBrowserDialer(address)
	if err := controller.ConfigureSSH(req.SSHConfig); err != "" {
		xray.SetBrowserDialer("")
		return fmt.Errorf("%s", err)
	}
	if err := controller.Start(req.Config, 0); err != nil {
		xray.SetBrowserDialer("")
		return err
	}
	return nil
}

var (
	aetherScanMu            sync.Mutex
	activeAetherScanCancel  context.CancelFunc
	activeAetherScanDone    chan struct{}
	activeAetherScanControl chan string
)

func cancelAetherScanAndWait() {
	aetherScanMu.Lock()
	cancel, done := activeAetherScanCancel, activeAetherScanDone
	aetherScanMu.Unlock()
	if cancel != nil {
		cancel()
	}
	if done != nil {
		<-done
	}
}

var protocolMu sync.Mutex

var (
	sniSpoofMu     sync.Mutex
	activeSniSpoof *snispoof.Server
)

func startSniSpoof(config snispoof.Config) error {
	sniSpoofMu.Lock()
	defer sniSpoofMu.Unlock()
	if activeSniSpoof != nil {
		return fmt.Errorf("Worker SNI Spoof is already running")
	}
	server, err := snispoof.Start(config)
	if err != nil {
		return err
	}
	activeSniSpoof = server
	return nil
}

// Stop the forwarder only after Xray has closed its local outbound connections.
func stopSniSpoof() {
	sniSpoofMu.Lock()
	server := activeSniSpoof
	activeSniSpoof = nil
	sniSpoofMu.Unlock()
	server.Stop()
}

// Stop both optional exit helpers concurrently; their process waits are bounded.
func stopExitProcesses() {
	var wg sync.WaitGroup
	wg.Add(3)
	go func() { defer wg.Done(); stopPsiphon() }()
	go func() { defer wg.Done(); stopTor() }()
	go func() { defer wg.Done(); stopAether() }()
	wg.Wait()
}

var (
	startControlMu    sync.Mutex
	activeStartCancel chan struct{}
	activeStartDone   chan struct{}
)

func cancelActiveStart() {
	startControlMu.Lock()
	cancel := activeStartCancel
	startControlMu.Unlock()
	if cancel == nil {
		return
	}
	select {
	case <-cancel:
	default:
		close(cancel)
	}
}

func waitForActiveStart() {
	startControlMu.Lock()
	done := activeStartDone
	startControlMu.Unlock()
	if done != nil {
		<-done
	}
}

func isStartCanceled(cancel <-chan struct{}) bool {
	select {
	case <-cancel:
		return true
	default:
		return false
	}
}

func systemProxyAddressFromConfig(config string) (string, error) {
	var parsed struct {
		Inbounds []struct {
			Tag  string `json:"tag"`
			Port uint16 `json:"port"`
		} `json:"inbounds"`
	}
	if err := json.Unmarshal([]byte(config), &parsed); err != nil {
		return "", fmt.Errorf("parse Xray inbounds for system proxy: %w", err)
	}
	for _, inbound := range parsed.Inbounds {
		if inbound.Tag != "mixed-in" {
			continue
		}
		if inbound.Port == 0 {
			return "", fmt.Errorf("Xray mixed-in inbound has an invalid port")
		}
		return fmt.Sprintf("127.0.0.1:%d", inbound.Port), nil
	}
	return "", fmt.Errorf("Xray config has no mixed-in inbound")
}

func runStart(controller *xray.Controller, root string, req request, cancel <-chan struct{}) response {
	mode := req.Mode
	if mode == "" {
		mode = "proxy"
	}
	if mode != "proxy" && mode != "systemProxy" && mode != "vpn" {
		return response{Error: "unsupported connection mode"}
	}
	if req.Config == "" {
		return response{Error: "Xray config is required"}
	}
	if mode == "vpn" && !tunSupported {
		return response{Error: tunUnsupportedMessage}
	}
	stopExitProcesses()
	stopErr := controller.Stop()
	stopSniSpoof()
	if stopErr != nil {
		return response{Error: "stop previous Xray session: " + stopErr.Error()}
	}
	if err := stopFirefoxProxy(); err != nil {
		return response{Error: "stop previous Firefox VPN session: " + err.Error()}
	}
	if err := restoreSystemProxy(); err != nil {
		return response{Error: "restore previous system proxy settings: " + err.Error()}
	}
	if isStartCanceled(cancel) {
		return response{Error: "Connection attempt canceled."}
	}
	firefoxAsExit := req.Exit == "firefox"
	// Firefox as the primary connection has no upstream proxy. As an exit, its
	// control-plane must use the Xray inbound opened below, so start it afterward.
	if req.FirefoxVPN && !firefoxAsExit {
		if err := startFirefoxProxy(root, ""); err != nil {
			return response{Error: "start Firefox VPN: " + err.Error()}
		}
	}
	if req.SniSpoof != nil {
		if err := startSniSpoof(*req.SniSpoof); err != nil {
			if req.FirefoxVPN && !firefoxAsExit {
				_ = stopFirefoxProxy()
			}
			return response{Error: "start Worker SNI Spoof: " + err.Error()}
		}
	}
	// The local spoof listener must be ready before Xray opens its Worker outbound.
	if err := startController(controller, req); err != nil {
		stopSniSpoof()
		if req.FirefoxVPN && !firefoxAsExit {
			_ = stopFirefoxProxy()
		}
		if mode == "vpn" && (strings.Contains(err.Error(), "operation not permitted") ||
			strings.Contains(err.Error(), "permission denied")) {
			return response{Error: "TUN mode needs administrator permission on Linux " +
				"(CAP_NET_ADMIN on the core, or approve the pkexec password prompt): " + err.Error()}
		}
		return response{Error: err.Error()}
	}
	cleanup := func() {
		stopExitProcesses()
		_ = stopFirefoxProxy()
		stopFirefoxCore()
		_ = controller.Stop()
		stopSniSpoof()
		xray.SetBrowserDialer("")
		_ = restoreSystemProxy()
	}
	if req.AetherProtocol != "" {
		if err := startAether(root, req, cancel); err != nil {
			cleanup()
			return response{Error: "start Aether: " + err.Error()}
		}
	}
	if firefoxAsExit {
		if err := startFirefoxProxy(root, "127.0.0.1:10828"); err != nil {
			cleanup()
			return response{Error: "start Firefox VPN exit: " + err.Error()}
		}
	}
	if req.Exit == "tor" {
		if err := startTor(root, req, cancel); err != nil {
			cleanup()
			return response{Error: "start Tor: " + err.Error()}
		}
	} else if req.Exit == "psiphon" {
		if err := startPsiphon(root, req, cancel); err != nil {
			cleanup()
			return response{Error: "start Psiphon: " + err.Error()}
		}
	} else if req.Exit == "aether" {
		if err := startAether(root, req, cancel); err != nil {
			cleanup()
			return response{Error: "start Aether: " + err.Error()}
		}
	} else if req.Exit != "" && req.Exit != "firefox" {
		cleanup()
		return response{Error: "unsupported exit process"}
	}
	if isStartCanceled(cancel) {
		cleanup()
		return response{Error: "Connection attempt canceled."}
	}
	if mode == "systemProxy" {
		address, err := systemProxyAddressFromConfig(req.Config)
		if err != nil {
			cleanup()
			return response{Error: "could not determine system proxy endpoint: " + err.Error()}
		}
		if err := applySystemProxy(address); err != nil {
			cleanup()
			return response{Error: "could not enable system proxy: " + err.Error()}
		}
	}
	return response{OK: true}
}

func writeResponse(res response) {
	protocolMu.Lock()
	defer protocolMu.Unlock()
	encoded, err := json.Marshal(res)
	if err != nil {
		return
	}
	fmt.Fprintln(os.Stdout, "NOTDEV:"+string(encoded))
}

func writeState(detail string) {
	writeResponse(response{Event: "state", Detail: detail})
}

func binaryVersion(path string, args ...string) string {
	if _, err := os.Stat(path); err != nil {
		return ""
	}
	output, err := exec.Command(path, args...).CombinedOutput()
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(output))
}

func main() {
	executable, err := os.Executable()
	if err != nil {
		fmt.Fprintln(os.Stderr, "locate NotDev core executable:", err)
		os.Exit(1)
	}
	if err := restoreSystemProxy(); err != nil {
		fmt.Fprintln(os.Stderr, "restore previous system proxy settings:", err)
	}
	root := filepath.Dir(executable)
	xray.InitEnv(filepath.Join(root, "assets"))
	xray.InitCertDir(desktopDataDir(root))
	controller := xray.NewController()
	scanner := bufio.NewScanner(os.Stdin)
	scanner.Buffer(make([]byte, 4096), 16*1024*1024)
	defer func() {
		cancelActiveStart()
		waitForActiveStart()
		cancelAetherScanAndWait()
		stopExitProcesses()
		_ = stopFirefoxProxy()
		_ = controller.Stop()
		stopSniSpoof()
		xray.SetBrowserDialer("")
		_ = restoreSystemProxy()
	}()

	for scanner.Scan() {
		var req request
		if err := json.Unmarshal(scanner.Bytes(), &req); err != nil {
			writeResponse(response{Error: "invalid request: " + err.Error()})
			continue
		}
		res := response{OK: true}
		switch req.Command {
		case "sshHostKey":
			fingerprint, err := xray.FetchSSHHostKeyFingerprint(req.SSHConfig)
			if err != nil {
				res = response{Error: err.Error()}
			} else {
				res = response{OK: true, Fingerprint: fingerprint}
			}
		case "start":
			startControlMu.Lock()
			if activeStartDone != nil {
				startControlMu.Unlock()
				writeResponse(response{Error: "A connection attempt is already running."})
				continue
			}
			cancel := make(chan struct{})
			done := make(chan struct{})
			activeStartCancel, activeStartDone = cancel, done
			startControlMu.Unlock()
			go func() {
				writeResponse(runStart(controller, filepath.Dir(executable), req, cancel))
				close(done)
				startControlMu.Lock()
				if activeStartDone == done {
					activeStartCancel, activeStartDone = nil, nil
				}
				startControlMu.Unlock()
			}()
			continue
		case "cancel":
			cancelActiveStart()
			continue
		case "stop":
			cancelActiveStart()
			waitForActiveStart()
			cancelAetherScanAndWait()
			stopExitProcesses()
			stopErr := controller.Stop()
			stopSniSpoof()
			firefoxErr := stopFirefoxProxy()
			xray.SetBrowserDialer("")
			proxyErr := restoreSystemProxy()
			if stopErr != nil {
				res = response{Error: stopErr.Error()}
			} else if proxyErr != nil {
				res = response{Error: proxyErr.Error()}
			} else if firefoxErr != nil {
				res = response{Error: firefoxErr.Error()}
			}
		case "firefox":
			value, err := handleFirefoxCommand(filepath.Dir(executable), req.FirefoxAction, req.FirefoxData)
			if err != nil {
				res = response{Error: err.Error()}
			} else {
				res = response{OK: true, Firefox: value}
			}
		case "status":
			res.Running = controller.IsRunning()
		case "traffic":
			res.Traffic = controller.OutboundTraffic()
		case "delay":
			ms, err := controller.MeasureDelay(req.URL)
			if err != nil {
				res = response{Error: err.Error(), Delay: -1}
			} else {
				res.Delay = ms
			}
		case "probeV2ray":
			pings, err := controller.ProbeOutbounds(req.Outbounds, req.URL)
			if err != nil {
				res = response{Error: err.Error()}
			} else {
				res.Pings = pings
			}
		case "testTorBridge":
			if err := testTorBridge(filepath.Dir(executable), req.TorBridgeLine); err != nil {
				res = response{Error: err.Error()}
			} else {
				res = response{OK: true}
			}
		case "checkDns":
			if req.DNS == "" {
				res = response{Error: "DNS test request is required"}
			} else {
				res.DNS = xray.CheckDNSJSON(req.DNS)
			}
		case "provisionAether":
			root := filepath.Dir(executable)
			exe := aetherExecutable(root)
			if controller.IsRunning() && strings.TrimSpace(req.AetherUpstream) == "" {
				res = response{Error: "The active connection proxy was not provided for Aether registration."}
			} else if err := ensureAetherIdentities(exe, req.AetherConfigDir, nil, req.AetherUpstream, ""); err != nil {
				res = response{Error: err.Error()}
			} else {
				res = response{OK: true}
			}
		case "renewAetherMasque":
			if controller.IsRunning() && strings.TrimSpace(req.AetherUpstream) == "" {
				res = response{Error: "The active connection proxy was not provided for Aether MASQUE registration."}
			} else {
				root := filepath.Dir(executable)
				exe := aetherExecutable(root)
				if err := renewAetherMasqueIdentity(exe, req.AetherConfigDir, req.AetherUpstream); err != nil {
					res = response{Error: err.Error()}
				} else {
					res = response{OK: true}
				}
			}
		case "renewAetherWg":
			if controller.IsRunning() && strings.TrimSpace(req.AetherUpstream) == "" {
				res = response{Error: "The active connection proxy was not provided for Aether WARP registration."}
			} else {
				root := filepath.Dir(executable)
				exe := aetherExecutable(root)
				if err := renewAetherWgIdentity(exe, req.AetherConfigDir, req.AetherUpstream); err != nil {
					res = response{Error: err.Error()}
				} else {
					res = response{OK: true}
				}
			}
		case "scanAether":
			if controller.IsRunning() {
				res = response{Error: "Disconnect before scanning Aether endpoints."}
			} else {
				aetherScanMu.Lock()
				if activeAetherScanDone != nil {
					aetherScanMu.Unlock()
					res = response{Error: "An Aether scan is already running."}
					break
				}
				ctx, cancel := context.WithCancel(context.Background())
				done := make(chan struct{})
				control := make(chan string, 8)
				activeAetherScanCancel, activeAetherScanDone, activeAetherScanControl = cancel, done, control
				aetherScanMu.Unlock()
				go func() {
					results, err := scanAether(filepath.Dir(executable), req, ctx, control, func(hit aetherScanHit) {
						writeResponse(response{Event: "aetherScanResult", AetherResults: []aetherScanHit{hit}})
					})
					cancel()
					if err != nil {
						writeResponse(response{Error: err.Error()})
					} else {
						writeResponse(response{OK: true, AetherResults: results})
					}
					aetherScanMu.Lock()
					if activeAetherScanDone == done {
						activeAetherScanCancel, activeAetherScanDone, activeAetherScanControl = nil, nil, nil
					}
					close(done)
					aetherScanMu.Unlock()
				}()
				continue
			}
		case "pauseAetherScan", "resumeAetherScan":
			aetherScanMu.Lock()
			control := activeAetherScanControl
			aetherScanMu.Unlock()
			if control != nil {
				action := "pause"
				if req.Command == "resumeAetherScan" {
					action = "resume"
				}
				select {
				case control <- action:
				default:
				}
			}
			continue
		case "cancelAetherScan":
			aetherScanMu.Lock()
			cancel := activeAetherScanCancel
			aetherScanMu.Unlock()
			if cancel != nil {
				cancel()
			}
			continue
		case "versions":
			root := filepath.Dir(executable)
			res.Xray = xray.Version()
			res.FirefoxCore = binaryVersion(filepath.Join(root, firefoxCoreName), "-version")
			res.Psiphon = binaryVersion(filepath.Join(root, "NotDev-Psiphon"+exeSuffix), "-version")
			res.Tor = binaryVersion(filepath.Join(root, "tor", "tor"+exeSuffix), "--version")
		case "shutdown":
			cancelActiveStart()
			waitForActiveStart()
			cancelAetherScanAndWait()
			stopExitProcesses()
			_ = controller.Stop()
			stopSniSpoof()
			stopFirefoxCore()
			_ = restoreSystemProxy()
			writeResponse(res)
			return
		default:
			res = response{Error: "unknown command"}
		}
		writeResponse(res)
	}
}
