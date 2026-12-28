//go:build darwin

package main

import "errors"

// macOS system proxy (networksetup per network service) is not wired yet;
// Proxy mode works, System Proxy fails clearly.
func applySystemProxy(address string) error {
	return errors.New("System Proxy mode is not available on macOS yet. Use Proxy mode.")
}

func restoreSystemProxy() error { return nil }
