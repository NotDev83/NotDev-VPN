package xray

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"strings"
	"sync/atomic"
	"time"

	"notdev/scanner"
	xnet "github.com/xtls/xray-core/common/net"
	"github.com/xtls/xray-core/common/session"
	"github.com/xtls/xray-core/core"
	"github.com/xtls/xray-core/features/outbound"
	"github.com/xtls/xray-core/infra/conf/serial"
)

type scannerProbe struct {
	instance     *core.Instance
	manager      outbound.Manager
	ownsInstance bool
	nextTag      atomic.Uint64
	template     json.RawMessage
	url          string
}

func newScannerProbe() (*scannerProbe, error) {
	if err := reserveCore("scanner"); err != nil {
		return nil, err
	}
	started := false
	defer func() {
		if !started {
			releaseCore()
		}
	}()
	config, err := serial.LoadJSONConfig(strings.NewReader(scannerBaseConfig))
	if err != nil {
		return nil, fmt.Errorf("parse scanner config: %w", err)
	}
	instance, err := core.New(config)
	if err != nil {
		return nil, fmt.Errorf("create scanner instance: %w", err)
	}
	if err := instance.Start(); err != nil {
		return nil, errors.Join(fmt.Errorf("start scanner instance: %w", err), instance.Close())
	}
	manager, ok := instance.GetFeature(outbound.ManagerType()).(outbound.Manager)
	if !ok {
		return nil, errors.Join(errors.New("scanner outbound manager unavailable"), instance.Close())
	}
	started = true
	return &scannerProbe{instance: instance, manager: manager, ownsInstance: true}, nil
}

func scannerProbeForInstance(instance *core.Instance) (*scannerProbe, error) {
	if instance == nil {
		return nil, errors.New("running Xray instance unavailable")
	}
	manager, ok := instance.GetFeature(outbound.ManagerType()).(outbound.Manager)
	if !ok {
		return nil, errors.New("running Xray outbound manager unavailable")
	}
	return &scannerProbe{instance: instance, manager: manager}, nil
}

func (p *scannerProbe) close() error {
	if !p.ownsInstance {
		return nil
	}
	err := p.instance.Close()
	releaseCore()
	return err
}

func (p *scannerProbe) Close() error {
	return p.close()
}

type scannerPhysicalInterface struct {
	Name      string
	Index     int
	IPv4Index int
	IPv6Index int
	IPv6      bool
}

func (*scannerProbe) physicalNetwork() (scannerPhysicalInterface, error) {
	return defaultScannerPhysicalInterface()
}

func scannerAddressIP(address string) net.IP {
	host := strings.Trim(address, "[]")
	if zone := strings.LastIndexByte(host, '%'); zone >= 0 {
		host = host[:zone]
	}
	return net.ParseIP(host)
}

func scannerAddressIsLoopback(address string) bool {
	address = strings.TrimSpace(address)
	if strings.EqualFold(strings.TrimSuffix(address, "."), "localhost") {
		return true
	}
	ip := scannerAddressIP(address)
	return ip != nil && ip.IsLoopback()
}

func setScannerPhysicalInterface(config map[string]json.RawMessage, name string) error {
	var streamSettings map[string]json.RawMessage
	if raw := config["streamSettings"]; len(raw) > 0 {
		if err := json.Unmarshal(raw, &streamSettings); err != nil {
			return fmt.Errorf("parse scanner stream settings: %w", err)
		}
	}
	if streamSettings == nil {
		streamSettings = make(map[string]json.RawMessage)
	}

	var socketSettings map[string]json.RawMessage
	if raw := streamSettings["sockopt"]; len(raw) > 0 {
		if err := json.Unmarshal(raw, &socketSettings); err != nil {
			return fmt.Errorf("parse scanner socket settings: %w", err)
		}
	}
	if socketSettings == nil {
		socketSettings = make(map[string]json.RawMessage)
	}
	encodedName, err := json.Marshal(name)
	if err != nil {
		return fmt.Errorf("encode scanner interface name: %w", err)
	}
	socketSettings["interface"] = encodedName
	encodedSocketSettings, err := json.Marshal(socketSettings)
	if err != nil {
		return fmt.Errorf("encode scanner socket settings: %w", err)
	}
	streamSettings["sockopt"] = encodedSocketSettings
	encodedStreamSettings, err := json.Marshal(streamSettings)
	if err != nil {
		return fmt.Errorf("encode scanner stream settings: %w", err)
	}
	config["streamSettings"] = encodedStreamSettings
	return nil
}

func setScannerDefaultString(settings map[string]json.RawMessage, key, value string) error {
	var fields map[string]json.RawMessage
	if raw := settings[key]; len(raw) > 0 {
		if err := json.Unmarshal(raw, &fields); err != nil {
			return fmt.Errorf("parse scanner %s: %w", key, err)
		}
	}
	if fields == nil {
		fields = make(map[string]json.RawMessage)
	}
	var current string
	if raw := fields["serverName"]; len(raw) > 0 {
		if err := json.Unmarshal(raw, &current); err != nil {
			return fmt.Errorf("parse scanner %s serverName: %w", key, err)
		}
	}
	if current == "" {
		encoded, err := json.Marshal(value)
		if err != nil {
			return err
		}
		fields["serverName"] = encoded
	}
	encoded, err := json.Marshal(fields)
	if err != nil {
		return fmt.Errorf("encode scanner %s: %w", key, err)
	}
	settings[key] = encoded
	return nil
}

// preserveScannerHostname keeps TLS SNI and transport host headers intact
// when the physical-network resolver replaces a domain with its IP address.
func preserveScannerHostname(config map[string]json.RawMessage, hostname string) error {
	raw := config["streamSettings"]
	if len(raw) == 0 {
		return nil
	}
	var stream map[string]json.RawMessage
	if err := json.Unmarshal(raw, &stream); err != nil {
		return fmt.Errorf("parse scanner stream settings: %w", err)
	}
	if stream == nil {
		return nil
	}
	var security string
	if raw := stream["security"]; len(raw) > 0 {
		if err := json.Unmarshal(raw, &security); err != nil {
			return fmt.Errorf("parse scanner stream security: %w", err)
		}
	}
	switch strings.ToLower(security) {
	case "tls":
		if err := setScannerDefaultString(stream, "tlsSettings", hostname); err != nil {
			return err
		}
	case "reality":
		if err := setScannerDefaultString(stream, "realitySettings", hostname); err != nil {
			return err
		}
	}

	for _, section := range []string{"httpupgradeSettings", "xhttpSettings", "splithttpSettings"} {
		raw := stream[section]
		if len(raw) == 0 {
			continue
		}
		var fields map[string]json.RawMessage
		if err := json.Unmarshal(raw, &fields); err != nil {
			return fmt.Errorf("parse scanner %s: %w", section, err)
		}
		var current string
		if value := fields["host"]; len(value) > 0 {
			if err := json.Unmarshal(value, &current); err != nil {
				return fmt.Errorf("parse scanner %s host: %w", section, err)
			}
		}
		if current == "" {
			fields["host"], _ = json.Marshal(hostname)
		}
		stream[section], _ = json.Marshal(fields)
	}

	if raw := stream["httpSettings"]; len(raw) > 0 {
		var httpSettings map[string]json.RawMessage
		if err := json.Unmarshal(raw, &httpSettings); err != nil {
			return fmt.Errorf("parse scanner HTTP settings: %w", err)
		}
		var hosts []string
		if rawHosts := httpSettings["host"]; len(rawHosts) > 0 {
			if err := json.Unmarshal(rawHosts, &hosts); err != nil {
				return fmt.Errorf("parse scanner HTTP hosts: %w", err)
			}
		}
		if len(hosts) == 0 {
			httpSettings["host"], _ = json.Marshal([]string{hostname})
		}
		stream["httpSettings"], _ = json.Marshal(httpSettings)
	}

	if raw := stream["wsSettings"]; len(raw) > 0 {
		var ws map[string]json.RawMessage
		if err := json.Unmarshal(raw, &ws); err != nil {
			return fmt.Errorf("parse scanner WebSocket settings: %w", err)
		}
		var headers map[string]json.RawMessage
		if rawHeaders := ws["headers"]; len(rawHeaders) > 0 {
			if err := json.Unmarshal(rawHeaders, &headers); err != nil {
				return fmt.Errorf("parse scanner WebSocket headers: %w", err)
			}
		}
		if headers == nil {
			headers = make(map[string]json.RawMessage)
		}
		var current string
		if rawHost := headers["Host"]; len(rawHost) > 0 {
			if err := json.Unmarshal(rawHost, &current); err != nil {
				return fmt.Errorf("parse scanner WebSocket Host header: %w", err)
			}
		}
		if current == "" {
			headers["Host"], _ = json.Marshal(hostname)
		}
		ws["headers"], _ = json.Marshal(headers)
		stream["wsSettings"], _ = json.Marshal(ws)
	}

	if raw := stream["grpcSettings"]; len(raw) > 0 {
		var grpc map[string]json.RawMessage
		if err := json.Unmarshal(raw, &grpc); err != nil {
			return fmt.Errorf("parse scanner gRPC settings: %w", err)
		}
		var authority string
		if rawAuthority := grpc["authority"]; len(rawAuthority) > 0 {
			if err := json.Unmarshal(rawAuthority, &authority); err != nil {
				return fmt.Errorf("parse scanner gRPC authority: %w", err)
			}
		}
		if authority == "" {
			grpc["authority"], _ = json.Marshal(hostname)
		}
		stream["grpcSettings"], _ = json.Marshal(grpc)
	}

	encoded, err := json.Marshal(stream)
	if err != nil {
		return fmt.Errorf("encode scanner stream settings: %w", err)
	}
	config["streamSettings"] = encoded
	return nil
}

type scannerSession struct {
	probe   *scannerProbe
	tag     string
	handler outbound.Handler
}

func (p *scannerProbe) Open(ctx context.Context, address string) (scanner.HTTPSession, error) {
	return p.open(ctx, address)
}

func (p *scannerProbe) open(ctx context.Context, address string) (scanner.HTTPSession, error) {
	return p.openWithTemplate(ctx, address, p.template)
}

func (p *scannerProbe) openWithTemplate(ctx context.Context, address string, template json.RawMessage) (scanner.HTTPSession, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	var config map[string]json.RawMessage
	if err := json.Unmarshal(template, &config); err != nil {
		return nil, fmt.Errorf("parse scanner outbound: %w", err)
	}
	if config == nil {
		return nil, errors.New("scanner outbound must be an object")
	}
	if !scannerAddressIsLoopback(address) {
		physical, err := p.physicalNetwork()
		if err != nil {
			return nil, fmt.Errorf("find physical network interface for V2Ray ping: %w", err)
		}
		if scannerAddressIP(address) == nil {
			hostname := strings.TrimSuffix(address, ".")
			resolved, err := resolveScannerAddress(ctx, address, physical)
			if err != nil {
				return nil, fmt.Errorf("resolve V2Ray server %q outside the app tunnel: %w", address, err)
			}
			if !scannerAddressIsLoopback(resolved) {
				if err := preserveScannerHostname(config, hostname); err != nil {
					return nil, err
				}
			}
			address = resolved
		}
		if !scannerAddressIsLoopback(address) {
			if err := setScannerPhysicalInterface(config, physical.Name); err != nil {
				return nil, err
			}
		}
	}
	var settings map[string]json.RawMessage
	if err := json.Unmarshal(config["settings"], &settings); err != nil || settings == nil {
		return nil, errors.New("scanner outbound settings must be an object")
	}
	{
		var protocol string
		if err := json.Unmarshal(config["protocol"], &protocol); err != nil {
			return nil, fmt.Errorf("parse scanner protocol: %w", err)
		}
		if protocol == "wireguard" {
			var peers []map[string]json.RawMessage
			if err := json.Unmarshal(settings["peers"], &peers); err != nil || len(peers) != 1 {
				return nil, errors.New("scanner WireGuard outbound must have exactly one peer")
			}
			var endpoint string
			if err := json.Unmarshal(peers[0]["endpoint"], &endpoint); err != nil {
				return nil, fmt.Errorf("parse scanner WireGuard endpoint: %w", err)
			}
			_, port, err := net.SplitHostPort(endpoint)
			if err != nil {
				return nil, fmt.Errorf("parse scanner WireGuard endpoint: %w", err)
			}
			peers[0]["endpoint"], err = json.Marshal(net.JoinHostPort(address, port))
			if err != nil {
				return nil, fmt.Errorf("encode scanner WireGuard endpoint: %w", err)
			}
			settings["peers"], err = json.Marshal(peers)
			if err != nil {
				return nil, fmt.Errorf("encode scanner WireGuard peer: %w", err)
			}
		} else {
			encodedAddress, err := json.Marshal(address)
			if err != nil {
				return nil, fmt.Errorf("encode scanner address: %w", err)
			}
			settings["address"] = encodedAddress
		}
	}
	var err error
	config["settings"], err = json.Marshal(settings)
	if err != nil {
		return nil, fmt.Errorf("encode scanner settings: %w", err)
	}
	tag := fmt.Sprintf("scanner-%d", p.nextTag.Add(1))
	config["tag"], err = json.Marshal(tag)
	if err != nil {
		return nil, fmt.Errorf("encode scanner tag: %w", err)
	}
	raw, err := json.Marshal(map[string]any{"outbounds": []map[string]json.RawMessage{config}})
	if err != nil {
		return nil, fmt.Errorf("encode scanner outbound: %w", err)
	}
	parsed, err := serial.LoadJSONConfig(strings.NewReader(string(raw)))
	if err != nil {
		return nil, fmt.Errorf("build scanner outbound: %w", err)
	}
	if err := core.AddOutboundHandler(p.instance, parsed.Outbound[0]); err != nil {
		if handler := p.manager.GetHandler(tag); handler != nil {
			return nil, errors.Join(fmt.Errorf("add scanner outbound: %w", err), p.manager.RemoveHandler(context.Background(), tag), handler.Close())
		}
		return nil, fmt.Errorf("add scanner outbound: %w", err)
	}
	handler := p.manager.GetHandler(tag)
	if handler == nil {
		return nil, errors.New("added scanner outbound not found")
	}
	return &scannerSession{probe: p, tag: tag, handler: handler}, nil
}

func (s *scannerSession) Close() error {
	return errors.Join(s.probe.manager.RemoveHandler(context.Background(), s.tag), s.handler.Close())
}

// Ping performs the same two GETs as Controller.MeasureDelay.
func (s *scannerSession) Ping(ctx context.Context) (time.Duration, error) {
	ctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	transport := &http.Transport{
		TLSHandshakeTimeout: 4 * time.Second,
		DialContext: func(ctx context.Context, network, addr string) (net.Conn, error) {
			dest, err := xnet.ParseDestination(network + ":" + addr)
			if err != nil {
				return nil, err
			}
			ctx = session.ContextWithContent(ctx, &session.Content{})
			ctx = session.SetForcedOutboundTagToContext(ctx, s.tag)
			return core.Dial(ctx, s.probe.instance, dest)
		},
	}
	defer transport.CloseIdleConnections()
	client := &http.Client{Transport: transport}
	var best time.Duration
	var lastErr error
	succeeded := false
	for range 2 {
		req, reqErr := http.NewRequestWithContext(ctx, http.MethodGet, s.probe.url, nil)
		if reqErr != nil {
			return 0, reqErr
		}
		start := time.Now()
		resp, reqErr := client.Do(req)
		if reqErr != nil {
			lastErr = reqErr
			continue
		}
		statusErr := error(nil)
		if resp.StatusCode < http.StatusOK || resp.StatusCode >= http.StatusMultipleChoices {
			statusErr = fmt.Errorf("scanner probe returned HTTP %s", resp.Status)
		}
		_, readErr := io.Copy(io.Discard, resp.Body)
		closeErr := resp.Body.Close()
		switch {
		case statusErr != nil:
			lastErr = statusErr
		case readErr != nil:
			lastErr = readErr
		case closeErr != nil:
			lastErr = closeErr
		default:
			elapsed := time.Since(start)
			if !succeeded || elapsed < best {
				best = elapsed
			}
			succeeded = true
		}
	}
	if !succeeded {
		return 0, lastErr
	}
	return best, nil
}
