//go:build linux

package main

// Linux TUN: Xray creates the TUN device and system routes itself; the
// core needs CAP_NET_ADMIN (setcap in the DEB/RPM install) or root
// (the app relaunches the core through pkexec for AppImage/portable).
const tunSupported = true
const tunUnsupportedMessage = ""
