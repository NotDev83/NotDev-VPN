// Package xray provides the Windows desktop adapter for NotDev VPN.
// It manages the Xray core instance, outbound probes, scanner bridge, networking helpers,
// SSH proxy integration, traffic counters, and browser dialer.
package xray

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"notdev/networking"
	"notdev/scanner"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"

	applog "github.com/xtls/xray-core/app/log"
	"github.com/xtls/xray-core/app/stats"
	commlog "github.com/xtls/xray-core/common/log"
	xnet "github.com/xtls/xray-core/common/net"
	"github.com/xtls/xray-core/core"
	"github.com/xtls/xray-core/infra/conf/serial"
	_ "github.com/xtls/xray-core/main/distro/all"
	"github.com/xtls/xray-core/transport/internet/browser_dialer"
	sshproxy "notdev/xray/sshproxy"
)

// ScannerBridge adapts the independent scanner API to the desktop scanner bridge's primitive API types.
// Its JSON methods are transport glue for the desktop application adapter.
type ScannerBridge struct {
	mu     sync.Mutex
	scan   *scanner.Scanner
	events <-chan scanner.Event
}

func NewScannerBridge() *ScannerBridge { return &ScannerBridge{} }

func (b *ScannerBridge) StartScan(optionsJSON string) string {
	options, err := scanner.ParseOptions(optionsJSON)
	if err != nil {
		return err.Error()
	}
	var probeOptions struct {
		Outbound json.RawMessage `json:"outbound"`
		ProbeURL string          `json:"probeUrl"`
	}
	if err := json.Unmarshal([]byte(optionsJSON), &probeOptions); err != nil {
		return fmt.Sprintf("scanner probe options: %v", err)
	}
	if len(probeOptions.Outbound) == 0 || probeOptions.ProbeURL == "" {
		return "scanner outbound and probe URL are required"
	}
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.scan != nil && b.scan.Running() {
		return "scanner is already running"
	}
	probe, err := newScannerProbe()
	if err != nil {
		return err.Error()
	}
	probe.template = probeOptions.Outbound
	probe.url = probeOptions.ProbeURL
	scan := scanner.New(probe)
	if err := scan.Start(context.Background(), options); err != nil {
		return errors.Join(err, probe.Close()).Error()
	}
	b.scan = scan
	b.events = scan.Events()
	return ""
}

func (b *ScannerBridge) PauseScan() string  { return b.controlScan((*scanner.Scanner).Pause) }
func (b *ScannerBridge) ResumeScan() string { return b.controlScan((*scanner.Scanner).Resume) }
func (b *ScannerBridge) StopScan() string   { return b.controlScan((*scanner.Scanner).Stop) }

func (b *ScannerBridge) controlScan(control func(*scanner.Scanner) error) string {
	b.mu.Lock()
	scan := b.scan
	b.mu.Unlock()
	if scan == nil {
		return "scanner is not running"
	}
	if err := control(scan); err != nil {
		return err.Error()
	}
	return ""
}

// PollEvent returns one JSON event, or an empty string after timeout / channel close.
func (b *ScannerBridge) PollEvent(timeoutMillis int) string {
	b.mu.Lock()
	events := b.events
	b.mu.Unlock()
	if events == nil {
		return ""
	}
	if timeoutMillis < 1 {
		timeoutMillis = 1
	}
	if timeoutMillis > 5000 {
		timeoutMillis = 5000
	}
	timer := time.NewTimer(time.Duration(timeoutMillis) * time.Millisecond)
	defer timer.Stop()
	select {
	case event, ok := <-events:
		if !ok {
			b.mu.Lock()
			if b.events == events {
				b.events = nil
			}
			b.mu.Unlock()
			return ""
		}
		encoded, err := json.Marshal(event)
		if err != nil {
			return `{"type":"error","message":"could not encode scanner event"}`
		}
		return string(encoded)
	case <-timer.C:
		return ""
	}
}

func (b *ScannerBridge) IsRunning() bool {
	b.mu.Lock()
	scan := b.scan
	b.mu.Unlock()
	return scan != nil && scan.Running()
}

func (b *ScannerBridge) CloseScan() {
	b.mu.Lock()
	scan := b.scan
	b.mu.Unlock()
	if scan != nil && scan.Running() {
		_ = scan.Stop()
	}
}

// Environment variables Xray-core reads.
const (
	envAsset         = "xray.location.asset"
	envCert          = "xray.location.cert"
	envTunFd         = "xray.tun.fd"
	envBrowserDialer = "xray.browser.dialer"
)

// InitEnv points Xray at dir for its geo files (geoip.dat, geosite.dat) and the
// certificates a config names without a path.
func InitEnv(dir string) {
	os.Setenv(envAsset, dir)
	os.Setenv(envCert, dir)
}

// InitCertDir lets desktop builds keep the user's private MITM CA beside the app,
// separately from the bundled geo assets directory.
func InitCertDir(dir string) {
	os.Setenv(envCert, dir)
}

// StartEchGateway starts the local ECH gateway for the app's Cloudflare API calls (see
// networking/); it returns an error message, or "" when it runs.
func StartEchGateway() string {
	if err := networking.Start(networking.DefaultAddress); err != nil {
		return err.Error()
	}
	return ""
}

// CheckDNSJSON adapts networking.CheckDNS to the desktop adapter's string-based API.
func CheckDNSJSON(reqJSON string) string {
	var req networking.DNSRequest
	if err := json.Unmarshal([]byte(reqJSON), &req); err != nil {
		return `{"ok":false}`
	}
	result, err := json.Marshal(networking.CheckDNS(context.Background(), req))
	if err != nil {
		return `{"ok":false}`
	}
	return string(result)
}

// Version is Xray-core's version, e.g. 26.10.21.
func Version() string {
	return core.Version()
}

// SetBrowserDialer sets the browser dialer's listen address, or turns it off ("").
func SetBrowserDialer(address string) {
	os.Setenv(envBrowserDialer, address)
	browser_dialer.Reload()
}

// FetchSSHHostKeyFingerprint discovers the SSH server identity without logging in.
func FetchSSHHostKeyFingerprint(configJSON string) (string, error) {
	return sshproxy.FetchHostKeyFingerprintJSON(configJSON)
}

// Controller runs one Xray instance at a time.
type Controller struct {
	probeMu   sync.Mutex
	mu        sync.Mutex
	instance  *core.Instance
	stats     *stats.Instance
	sshConfig string
	sshServer *sshproxy.Server
}

var coreReservation struct {
	sync.Mutex
	owner string
}

func reserveCore(owner string) error {
	coreReservation.Lock()
	defer coreReservation.Unlock()
	if coreReservation.owner != "" {
		return fmt.Errorf("cannot start %s while %s is running", owner, coreReservation.owner)
	}
	coreReservation.owner = owner
	return nil
}

func releaseCore() {
	coreReservation.Lock()
	coreReservation.owner = ""
	coreReservation.Unlock()
}

var registerConsole sync.Once

// NewController sends Xray's console log (when the config names no log file) to stdout.
func NewController() *Controller {
	registerConsole.Do(func() {
		applog.HandlerCreators[applog.LogType_Console] = func(applog.LogType, applog.HandlerCreatorOptions) (commlog.Handler, error) {
			return commlog.NewLogger(func() commlog.Writer { return stdoutWriter{log.New(os.Stdout, "", 0)} }), nil
		}
	})
	return &Controller{}
}

type stdoutWriter struct{ logger *log.Logger }

func (w stdoutWriter) Write(s string) error {
	w.logger.Print(s)
	return nil
}

func (stdoutWriter) Close() error { return nil }

// IsRunning: an instance is up.
func (c *Controller) IsRunning() bool {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.instance != nil
}

// ConfigureSSH sets the SSH settings for the next connection. An empty string disables SSH.
func (c *Controller) ConfigureSSH(configJSON string) string {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.instance != nil || c.sshServer != nil {
		return "cannot change SSH settings while Xray is running"
	}
	c.sshConfig = configJSON
	return ""
}

// Start starts an instance from the JSON config, with the TUN device tunFd (0: none, for proxy
// mode). Does nothing while one is running.
func (c *Controller) Start(config string, tunFd int32) error {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.instance != nil {
		return nil
	}
	if err := reserveCore("VPN"); err != nil {
		return err
	}
	started := false
	defer func() {
		if !started {
			releaseCore()
		}
	}()
	os.Setenv(envTunFd, strconv.Itoa(int(tunFd)))

	parsed, err := serial.LoadJSONConfig(strings.NewReader(config))
	if err != nil {
		return fmt.Errorf("config error: %w", err)
	}
	instance, err := core.New(parsed)
	if err != nil {
		return fmt.Errorf("core init failed: %w", err)
	}
	var sshServer *sshproxy.Server
	if c.sshConfig != "" {
		sshServer, err = sshproxy.StartJSON(c.sshConfig)
		if err != nil {
			instance.Close()
			return fmt.Errorf("SSH failed: %w", err)
		}
	}
	if err := instance.Start(); err != nil {
		instance.Close()
		sshServer.Stop()
		return fmt.Errorf("startup failed: %w", err)
	}
	c.instance = instance
	c.sshServer = sshServer
	c.stats = instance.Stats
	started = true
	return nil
}

// Stop stops the running instance, if any.
func (c *Controller) Stop() error {
	c.probeMu.Lock()
	defer c.probeMu.Unlock()
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.instance == nil && c.sshServer == nil {
		return nil
	}
	var err error
	if c.instance != nil {
		err = c.instance.Close()
	}
	c.instance, c.stats = nil, nil
	if c.sshServer != nil {
		c.sshServer.Stop()
		c.sshServer = nil
	}
	releaseCore()
	return err
}

// ProbeOutbounds measures saved V2Ray configs without stopping an active VPN tunnel.
func (c *Controller) ProbeOutbounds(probes []OutboundProbe, probeURLs ...string) ([]OutboundProbeResult, error) {
	c.probeMu.Lock()
	defer c.probeMu.Unlock()
	c.mu.Lock()
	instance := c.instance
	c.mu.Unlock()
	if instance == nil {
		return ProbeOutbounds(probes, probeURLs...)
	}
	return probeOutboundsOnInstance(instance, probes, probeURLs...)
}

// OutboundTraffic reads and resets the outbound traffic counters (the config's policy turns
// them on): "tag,uplink|downlink,bytes;" for each counter above 0.
func (c *Controller) OutboundTraffic() string {
	c.mu.Lock()
	manager := c.stats
	c.mu.Unlock()
	if manager == nil {
		return ""
	}
	var b strings.Builder
	manager.VisitCounters(func(name string, counter stats.Counter) bool {
		// outbound>>>tag>>>traffic>>>uplink
		parts := strings.Split(name, ">>>")
		if len(parts) != 4 || parts[0] != "outbound" || parts[2] != "traffic" {
			return true
		}
		if bytes := counter.Set(0); bytes > 0 {
			fmt.Fprintf(&b, "%s,%s,%d;", parts[1], parts[3], bytes)
		}
		return true
	})
	return b.String()
}

// MeasureDelay is the time in ms for a GET of url (a 204 / 200 page) through the running
// instance, the faster of two tries on one connection, so the second skips the handshakes.
func (c *Controller) MeasureDelay(url string) (int64, error) {
	// Do not make one blocked probe host a single point of failure. Some networks
	// can reach Cloudflare but not Google (or the reverse), especially through chains.
	candidates := []string{
		url,
		"https://cp.cloudflare.com/generate_204",
		"https://connectivitycheck.gstatic.com/generate_204",
		"https://www.google.com/generate_204",
		"https://www.cloudflare.com/cdn-cgi/trace",
	}
	seen := make(map[string]bool, len(candidates))
	var lastErr error
	for _, candidate := range candidates {
		if candidate == "" || seen[candidate] {
			continue
		}
		seen[candidate] = true
		ms, err := c.measureDelayURL(candidate, 4*time.Second)
		if err == nil {
			return ms, nil
		}
		lastErr = err
	}
	if lastErr == nil {
		lastErr = errors.New("no connectivity probe URL configured")
	}
	return -1, lastErr
}

func (c *Controller) measureDelayURL(url string, timeout time.Duration) (int64, error) {
	c.mu.Lock()
	instance := c.instance
	c.mu.Unlock()
	if instance == nil {
		return -1, errors.New("not running")
	}
	ctx, cancel := context.WithTimeout(context.Background(), timeout)
	defer cancel()

	transport := &http.Transport{
		TLSHandshakeTimeout: 3 * time.Second,
		DialContext: func(ctx context.Context, network, addr string) (net.Conn, error) {
			dest, err := xnet.ParseDestination(network + ":" + addr)
			if err != nil {
				return nil, err
			}
			return core.Dial(ctx, instance, dest)
		},
	}
	defer transport.CloseIdleConnections()
	client := &http.Client{Transport: transport}

	best := int64(-1)
	var lastErr error
	for range 2 {
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
		if err != nil {
			return -1, err
		}
		start := time.Now()
		resp, err := client.Do(req)
		if err != nil {
			lastErr = err
			continue
		}
		_, err = io.Copy(io.Discard, resp.Body)
		resp.Body.Close()
		switch {
		case resp.StatusCode != http.StatusOK && resp.StatusCode != http.StatusNoContent:
			lastErr = fmt.Errorf("HTTP %s", resp.Status)
		case err != nil:
			lastErr = err
		default:
			if ms := time.Since(start).Milliseconds(); best < 0 || ms < best {
				best = ms
			}
		}
	}
	if best < 0 {
		return -1, lastErr
	}
	return best, nil
}

// / OutboundProbe is one V2Ray config to measure through a temporary Xray outbound.
type OutboundProbe struct {
	ID     string          `json:"id"`
	Config json.RawMessage `json:"config"`
}

// / OutboundProbeResult reports real HTTP delay through the selected Xray outbound.
type OutboundProbeResult struct {
	ID    string `json:"id"`
	Delay int64  `json:"delay"`
	Error string `json:"error,omitempty"`
}

// ProbeOutbounds starts one isolated Xray instance and measures each config through its
// actual protocol, transport and TLS handshake. It never substitutes raw TCP connect time.
func ProbeOutbounds(probes []OutboundProbe, probeURLs ...string) ([]OutboundProbeResult, error) {
	if len(probes) == 0 {
		return nil, errors.New("no V2Ray configs to probe")
	}
	probe, err := newScannerProbe()
	if err != nil {
		return nil, err
	}
	defer probe.Close()
	return probeOutboundsWithProbe(probe, probes, probeURLs...)
}

func probeOutboundsOnInstance(instance *core.Instance, probes []OutboundProbe, probeURLs ...string) ([]OutboundProbeResult, error) {
	if len(probes) == 0 {
		return nil, errors.New("no V2Ray configs to probe")
	}
	probe, err := scannerProbeForInstance(instance)
	if err != nil {
		return nil, err
	}
	return probeOutboundsWithProbe(probe, probes, probeURLs...)
}

func selectedOutboundProbeURL(urls []string) string {
	if len(urls) > 0 && strings.TrimSpace(urls[0]) != "" {
		return strings.TrimSpace(urls[0])
	}
	return "https://www.gstatic.com/generate_204"
}

func probeOutboundsWithProbe(probe *scannerProbe, probes []OutboundProbe, probeURLs ...string) ([]OutboundProbeResult, error) {
	probe.url = selectedOutboundProbeURL(probeURLs)
	results := make([]OutboundProbeResult, len(probes))
	var wg sync.WaitGroup

	for index := range probes {
		item := probes[index]
		wg.Add(1)
		go func(index int, item OutboundProbe) {
			defer wg.Done()
			result := OutboundProbeResult{ID: item.ID, Delay: -1}
			if item.ID == "" || len(item.Config) == 0 {
				result.Error = "missing config ID or outbound"
				results[index] = result
				return
			}

			var config struct {
				Settings struct {
					Address string `json:"address"`
				} `json:"settings"`
			}
			if err := json.Unmarshal(item.Config, &config); err != nil || config.Settings.Address == "" {
				result.Error = "invalid outbound settings or server address"
				results[index] = result
				return
			}

			ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			proxySession, openErr := probe.openWithTemplate(ctx, config.Settings.Address, item.Config)
			if openErr != nil {
				result.Error = openErr.Error()
				cancel()
				results[index] = result
				return
			}

			delay, pingErr := proxySession.Ping(ctx)
			closeErr := proxySession.Close()
			cancel()
			switch {
			case pingErr != nil:
				result.Error = pingErr.Error()
			case closeErr != nil:
				result.Error = closeErr.Error()
			default:
				result.Delay = delay.Milliseconds()
			}
			results[index] = result
		}(index, item)
	}

	wg.Wait()
	return results, nil
}

// ProbeOutboundsJSON is the gomobile-friendly form of ProbeOutbounds for
// Android: probes is a JSON array of {"id","config"} and the result is a JSON
// array of {"id","delay","error"}. Returns "" plus error text on failure via
// a JSON object {"error": "..."}.
func (c *Controller) ProbeOutboundsJSON(probesJSON string, probeURL string) string {
	var probes []OutboundProbe
	if err := json.Unmarshal([]byte(probesJSON), &probes); err != nil {
		out, _ := json.Marshal(map[string]string{"error": err.Error()})
		return string(out)
	}
	results, err := c.ProbeOutbounds(probes, probeURL)
	if err != nil {
		out, _ := json.Marshal(map[string]string{"error": err.Error()})
		return string(out)
	}
	out, _ := json.Marshal(results)
	return string(out)
}
