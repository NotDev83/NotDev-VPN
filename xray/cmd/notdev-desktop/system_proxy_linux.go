//go:build linux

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

// GNOME system proxy via gsettings (org.gnome.system.proxy). This is what
// GNOME, and apps honouring the desktop proxy settings, read. The previous
// values are snapshotted to disk first (same contract as Windows) so a
// crash or a later launch can restore them exactly.
type systemProxySnapshot struct {
	Mode       string   `json:"mode"`
	UseSame    bool     `json:"useSameProxy"`
	HTTPHost   string   `json:"httpHost"`
	HTTPPort   int      `json:"httpPort"`
	HTTPSHost  string   `json:"httpsHost"`
	HTTPSPort  int      `json:"httpsPort"`
	SocksHost  string   `json:"socksHost"`
	SocksPort  int      `json:"socksPort"`
	IgnoreList []string `json:"ignoreHosts"`
}

var proxySnapshot *systemProxySnapshot

func proxySnapshotPath() (string, error) {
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

func saveProxySnapshot(s *systemProxySnapshot) error {
	path, err := proxySnapshotPath()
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

func loadProxySnapshot() (*systemProxySnapshot, error) {
	path, err := proxySnapshotPath()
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
	var s systemProxySnapshot
	if err := json.Unmarshal(data, &s); err != nil {
		return nil, fmt.Errorf("read saved system proxy settings: %w", err)
	}
	return &s, nil
}

func gsettingsGet(schema, key string) (string, error) {
	out, err := exec.Command("gsettings", "get", schema, key).Output()
	if err != nil {
		return "", fmt.Errorf("gsettings get %s %s: %w", schema, key, err)
	}
	return strings.TrimSpace(string(out)), nil
}

func gsettingsSet(schema, key, value string) error {
	if out, err := exec.Command("gsettings", "set", schema, key, value).CombinedOutput(); err != nil {
		return fmt.Errorf("gsettings set %s %s: %w (%s)", schema, key, err, strings.TrimSpace(string(out)))
	}
	return nil
}

func gsettingsString(schema, key string) string {
	value, err := gsettingsGet(schema, key)
	if err != nil {
		return ""
	}
	unquoted, err := strconv.Unquote(value)
	if err != nil {
		return strings.Trim(value, "'")
	}
	return unquoted
}

func gsettingsInt(schema, key string) int {
	value, err := gsettingsGet(schema, key)
	if err != nil {
		return 0
	}
	n, _ := strconv.Atoi(value)
	return n
}

func gsettingsBool(schema, key string) bool {
	value, err := gsettingsGet(schema, key)
	return err == nil && value == "true"
}

// ignore-hosts is a GVariant string array: ['localhost', '127.0.0.0/8'].
func gsettingsStringList(schema, key string) []string {
	value, err := gsettingsGet(schema, key)
	if err != nil {
		return nil
	}
	value = strings.TrimSpace(strings.TrimSuffix(strings.TrimPrefix(value, "["), "]"))
	if value == "" || strings.HasPrefix(value, "@as") {
		return nil
	}
	var list []string
	for _, item := range strings.Split(value, ",") {
		item = strings.TrimSpace(item)
		if unquoted, err := strconv.Unquote(item); err == nil {
			list = append(list, unquoted)
		} else {
			list = append(list, strings.Trim(item, "'"))
		}
	}
	return list
}

func gvariantStringList(list []string) string {
	if len(list) == 0 {
		return "@as []"
	}
	quoted := make([]string, len(list))
	for i, item := range list {
		quoted[i] = strconv.Quote(item)
	}
	return "[" + strings.Join(quoted, ", ") + "]"
}

const (
	proxySchema      = "org.gnome.system.proxy"
	proxyHTTPSchema  = "org.gnome.system.proxy.http"
	proxyHTTPSSchema = "org.gnome.system.proxy.https"
	proxySocksSchema = "org.gnome.system.proxy.socks"
)

func readSystemProxySnapshot() (*systemProxySnapshot, error) {
	if _, err := exec.LookPath("gsettings"); err != nil {
		return nil, fmt.Errorf("gsettings was not found; System Proxy mode needs GNOME proxy settings (install gsettings-desktop-schemas / glib2 tools), or use Proxy mode")
	}
	mode, err := gsettingsGet(proxySchema, "mode")
	if err != nil {
		return nil, fmt.Errorf("read GNOME proxy settings (is gsettings-desktop-schemas installed?): %w", err)
	}
	return &systemProxySnapshot{
		Mode:       strings.Trim(mode, "'"),
		UseSame:    gsettingsBool(proxySchema, "use-same-proxy"),
		HTTPHost:   gsettingsString(proxyHTTPSchema, "host"),
		HTTPPort:   gsettingsInt(proxyHTTPSchema, "port"),
		HTTPSHost:  gsettingsString(proxyHTTPSSchema, "host"),
		HTTPSPort:  gsettingsInt(proxyHTTPSSchema, "port"),
		SocksHost:  gsettingsString(proxySocksSchema, "host"),
		SocksPort:  gsettingsInt(proxySocksSchema, "port"),
		IgnoreList: gsettingsStringList(proxySchema, "ignore-hosts"),
	}, nil
}

func writeSystemProxy(s *systemProxySnapshot) error {
	steps := []struct{ schema, key, value string }{
		{proxyHTTPSchema, "host", strconv.Quote(s.HTTPHost)},
		{proxyHTTPSchema, "port", strconv.Itoa(s.HTTPPort)},
		{proxyHTTPSSchema, "host", strconv.Quote(s.HTTPSHost)},
		{proxyHTTPSSchema, "port", strconv.Itoa(s.HTTPSPort)},
		{proxySocksSchema, "host", strconv.Quote(s.SocksHost)},
		{proxySocksSchema, "port", strconv.Itoa(s.SocksPort)},
		{proxySchema, "use-same-proxy", strconv.FormatBool(s.UseSame)},
		{proxySchema, "ignore-hosts", gvariantStringList(s.IgnoreList)},
		// Mode last, so the desktop never sees a half-written manual proxy.
		{proxySchema, "mode", strconv.Quote(s.Mode)},
	}
	for _, step := range steps {
		if err := gsettingsSet(step.schema, step.key, step.value); err != nil {
			return err
		}
	}
	return nil
}

// applySystemProxy stores the user's previous GNOME proxy settings before
// pointing HTTP/HTTPS/SOCKS at NotDev's local mixed inbound.
func applySystemProxy(address string) error {
	if proxySnapshot != nil {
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
	snapshot, err := readSystemProxySnapshot()
	if err != nil {
		return err
	}
	if err := saveProxySnapshot(snapshot); err != nil {
		return fmt.Errorf("save previous system proxy settings: %w", err)
	}
	proxySnapshot = snapshot
	ignore := snapshot.IgnoreList
	for _, local := range []string{"localhost", "127.0.0.0/8", "::1"} {
		found := false
		for _, item := range ignore {
			if item == local {
				found = true
			}
		}
		if !found {
			ignore = append(ignore, local)
		}
	}
	applied := &systemProxySnapshot{
		Mode: "manual", UseSame: true,
		HTTPHost: host, HTTPPort: port,
		HTTPSHost: host, HTTPSPort: port,
		SocksHost: host, SocksPort: port,
		IgnoreList: ignore,
	}
	if err := writeSystemProxy(applied); err != nil {
		_ = restoreSystemProxy()
		return err
	}
	return nil
}

// restoreSystemProxy puts the exact previous GNOME proxy values back.
func restoreSystemProxy() error {
	s := proxySnapshot
	if s == nil {
		var err error
		s, err = loadProxySnapshot()
		if err != nil || s == nil {
			return err
		}
	}
	if err := writeSystemProxy(s); err != nil {
		return err
	}
	path, err := proxySnapshotPath()
	if err != nil {
		return err
	}
	if err := os.Remove(path); err != nil && !os.IsNotExist(err) {
		return err
	}
	proxySnapshot = nil
	return nil
}
