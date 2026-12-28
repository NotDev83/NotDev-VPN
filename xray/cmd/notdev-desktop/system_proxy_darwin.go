//go:build darwin

package main

import (
	"encoding/json"
	"fmt"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
)

// macOS system proxy via networksetup, per enabled network service
// (Wi-Fi, Ethernet, ...). The previous values of every service are
// snapshotted to disk first (same contract as Windows/Linux) so a crash
// or a later launch can restore them exactly. Proxy changes can require
// administrator rights: the commands first run directly, and if macOS
// refuses, the whole batch is retried once through an administrator
// prompt (osascript), so the user sees at most one password dialog.

type darwinProxyEndpoint struct {
	Enabled bool   `json:"enabled"`
	Server  string `json:"server"`
	Port    int    `json:"port"`
}

type darwinServiceProxy struct {
	Service string              `json:"service"`
	Web     darwinProxyEndpoint `json:"web"`
	Secure  darwinProxyEndpoint `json:"secure"`
	Socks   darwinProxyEndpoint `json:"socks"`
	Bypass  []string            `json:"bypass,omitempty"`
}

type darwinProxySnapshot struct {
	Services []darwinServiceProxy `json:"services"`
}

var darwinSnapshot *darwinProxySnapshot

func darwinProxySnapshotPath() (string, error) {
	root, err := os.UserConfigDir()
	if err != nil {
		return "", err
	}
	dir := filepath.Join(root, "NotDev")
	if err := os.MkdirAll(dir, 0700); err != nil {
		return "", err
	}
	return filepath.Join(dir, "system-proxy.json"), nil
}

func saveDarwinProxySnapshot(s *darwinProxySnapshot) error {
	path, err := darwinProxySnapshotPath()
	if err != nil {
		return err
	}
	data, err := json.Marshal(s)
	if err != nil {
		return err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, data, 0600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

func loadDarwinProxySnapshot() (*darwinProxySnapshot, error) {
	path, err := darwinProxySnapshotPath()
	if err != nil {
		return nil, err
	}
	data, err := os.ReadFile(path)
	if os.IsNotExist(err) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	var s darwinProxySnapshot
	if err := json.Unmarshal(data, &s); err != nil {
		return nil, fmt.Errorf("read saved system proxy settings: %w", err)
	}
	return &s, nil
}

func networksetup(args ...string) (string, error) {
	out, err := exec.Command("/usr/sbin/networksetup", args...).CombinedOutput()
	if err != nil {
		return "", fmt.Errorf("networksetup %s: %w (%s)",
			strings.Join(args, " "), err, strings.TrimSpace(string(out)))
	}
	return string(out), nil
}

// parseNetworkServices reads `networksetup -listallnetworkservices`:
// a header line, then one service per line; a leading "* " marks a
// disabled service, which is skipped.
func parseNetworkServices(output string) []string {
	var services []string
	for _, line := range strings.Split(output, "\n") {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "An asterisk") {
			continue
		}
		if strings.HasPrefix(line, "*") {
			continue
		}
		services = append(services, line)
	}
	return services
}

// parseProxyEndpoint reads -getwebproxy/-getsecurewebproxy/
// -getsocksfirewallproxy output:
//
//	Enabled: Yes
//	Server: 127.0.0.1
//	Port: 10880
//	Authenticated Proxy Enabled: 0
func parseProxyEndpoint(output string) darwinProxyEndpoint {
	var endpoint darwinProxyEndpoint
	for _, line := range strings.Split(output, "\n") {
		key, value, ok := strings.Cut(line, ":")
		if !ok {
			continue
		}
		value = strings.TrimSpace(value)
		switch strings.TrimSpace(key) {
		case "Enabled":
			endpoint.Enabled = strings.EqualFold(value, "Yes")
		case "Server":
			endpoint.Server = value
		case "Port":
			endpoint.Port, _ = strconv.Atoi(value)
		}
	}
	return endpoint
}

// parseBypassDomains reads -getproxybypassdomains: one domain per line,
// or "There aren't any bypass domains set on <service>." when empty.
func parseBypassDomains(output string) []string {
	var domains []string
	for _, line := range strings.Split(output, "\n") {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "There aren't any") {
			continue
		}
		domains = append(domains, line)
	}
	return domains
}

func readDarwinProxySnapshot() (*darwinProxySnapshot, error) {
	list, err := networksetup("-listallnetworkservices")
	if err != nil {
		return nil, err
	}
	services := parseNetworkServices(list)
	if len(services) == 0 {
		return nil, fmt.Errorf("no enabled macOS network service was found for System Proxy mode")
	}
	snapshot := &darwinProxySnapshot{}
	for _, service := range services {
		entry := darwinServiceProxy{Service: service}
		for _, target := range []struct {
			flag string
			into *darwinProxyEndpoint
		}{
			{"-getwebproxy", &entry.Web},
			{"-getsecurewebproxy", &entry.Secure},
			{"-getsocksfirewallproxy", &entry.Socks},
		} {
			out, err := networksetup(target.flag, service)
			if err != nil {
				return nil, err
			}
			*target.into = parseProxyEndpoint(out)
		}
		out, err := networksetup("-getproxybypassdomains", service)
		if err != nil {
			return nil, err
		}
		entry.Bypass = parseBypassDomains(out)
		snapshot.Services = append(snapshot.Services, entry)
	}
	return snapshot, nil
}

// runNetworksetupBatch runs every command directly; if macOS refuses
// (proxy changes can need administrator rights), the whole idempotent
// batch is retried once behind a single administrator prompt.
func runNetworksetupBatch(commands [][]string) error {
	var firstErr error
	for _, args := range commands {
		if _, err := networksetup(args...); err != nil {
			firstErr = err
			break
		}
	}
	if firstErr == nil {
		return nil
	}
	var script strings.Builder
	for i, args := range commands {
		if i > 0 {
			script.WriteString(" && ")
		}
		script.WriteString("/usr/sbin/networksetup")
		for _, arg := range args {
			script.WriteString(" ")
			script.WriteString(shellQuote(arg))
		}
	}
	appleScript := "do shell script " + strconv.Quote(script.String()) +
		" with administrator privileges"
	out, err := exec.Command("/usr/bin/osascript", "-e", appleScript).CombinedOutput()
	if err != nil {
		return fmt.Errorf("set macOS system proxy (administrator rights are required): %w (%s); direct attempt: %v",
			err, strings.TrimSpace(string(out)), firstErr)
	}
	return nil
}

func shellQuote(value string) string {
	return "'" + strings.ReplaceAll(value, "'", `'\''`) + "'"
}

func proxyCommands(service, host string, port int, bypass []string) [][]string {
	portText := strconv.Itoa(port)
	commands := [][]string{
		{"-setwebproxy", service, host, portText},
		{"-setsecurewebproxy", service, host, portText},
		{"-setsocksfirewallproxy", service, host, portText},
		{"-setwebproxystate", service, "on"},
		{"-setsecurewebproxystate", service, "on"},
		{"-setsocksfirewallproxystate", service, "on"},
	}
	commands = append(commands, bypassCommand(service, bypass))
	return commands
}

func bypassCommand(service string, bypass []string) []string {
	if len(bypass) == 0 {
		// networksetup clears the list with the literal word Empty.
		return []string{"-setproxybypassdomains", service, "Empty"}
	}
	return append([]string{"-setproxybypassdomains", service}, bypass...)
}

func restoreCommands(entry darwinServiceProxy) [][]string {
	var commands [][]string
	for _, target := range []struct {
		setFlag   string
		stateFlag string
		endpoint  darwinProxyEndpoint
	}{
		{"-setwebproxy", "-setwebproxystate", entry.Web},
		{"-setsecurewebproxy", "-setsecurewebproxystate", entry.Secure},
		{"-setsocksfirewallproxy", "-setsocksfirewallproxystate", entry.Socks},
	} {
		if target.endpoint.Server != "" {
			commands = append(commands, []string{
				target.setFlag, entry.Service, target.endpoint.Server,
				strconv.Itoa(target.endpoint.Port),
			})
		}
		state := "off"
		if target.endpoint.Enabled {
			state = "on"
		}
		commands = append(commands, []string{target.stateFlag, entry.Service, state})
	}
	commands = append(commands, bypassCommand(entry.Service, entry.Bypass))
	return commands
}

// applySystemProxy stores every enabled service's previous proxy settings
// before pointing HTTP/HTTPS/SOCKS at NotDev's local mixed inbound.
func applySystemProxy(address string) error {
	if darwinSnapshot != nil {
		return fmt.Errorf("system proxy is already managed by NotDev")
	}
	host, portText, err := net.SplitHostPort(address)
	if err != nil {
		return fmt.Errorf("invalid system proxy address %q: %w", address, err)
	}
	port, err := strconv.Atoi(portText)
	if err != nil || port < 1 || port > 65535 {
		return fmt.Errorf("invalid system proxy port %q", portText)
	}
	snapshot, err := readDarwinProxySnapshot()
	if err != nil {
		return err
	}
	if err := saveDarwinProxySnapshot(snapshot); err != nil {
		return fmt.Errorf("save previous system proxy settings: %w", err)
	}
	darwinSnapshot = snapshot
	var commands [][]string
	for _, entry := range snapshot.Services {
		bypass := append([]string{}, entry.Bypass...)
		for _, local := range []string{"localhost", "127.0.0.1", "::1", "*.local"} {
			found := false
			for _, item := range bypass {
				if item == local {
					found = true
				}
			}
			if !found {
				bypass = append(bypass, local)
			}
		}
		commands = append(commands, proxyCommands(entry.Service, host, port, bypass)...)
	}
	if err := runNetworksetupBatch(commands); err != nil {
		_ = restoreSystemProxy()
		return err
	}
	return nil
}

// restoreSystemProxy puts every service's exact previous values back.
func restoreSystemProxy() error {
	snapshot := darwinSnapshot
	if snapshot == nil {
		var err error
		snapshot, err = loadDarwinProxySnapshot()
		if err != nil || snapshot == nil {
			return err
		}
	}
	var commands [][]string
	for _, entry := range snapshot.Services {
		commands = append(commands, restoreCommands(entry)...)
	}
	if err := runNetworksetupBatch(commands); err != nil {
		return err
	}
	path, err := darwinProxySnapshotPath()
	if err != nil {
		return err
	}
	if err := os.Remove(path); err != nil && !os.IsNotExist(err) {
		return err
	}
	darwinSnapshot = nil
	return nil
}
