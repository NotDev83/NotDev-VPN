//go:build darwin

package main

// macOS TUN needs a privileged helper that does not exist yet. Proxy and
// System Proxy modes work unprivileged; VPN (TUN) mode fails clearly.
const tunSupported = false
const tunUnsupportedMessage = "TUN (VPN) mode is not available on macOS yet. Use System Proxy or Proxy mode."
