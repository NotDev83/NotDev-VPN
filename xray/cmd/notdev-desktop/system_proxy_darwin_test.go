//go:build darwin

package main

import "testing"

func TestParseNetworkServices(t *testing.T) {
	output := "An asterisk (*) denotes that a network service is disabled.\n" +
		"Wi-Fi\n*Bluetooth PAN\nThunderbolt Bridge\n"
	services := parseNetworkServices(output)
	if len(services) != 2 || services[0] != "Wi-Fi" || services[1] != "Thunderbolt Bridge" {
		t.Fatalf("services = %v", services)
	}
}

func TestParseProxyEndpoint(t *testing.T) {
	endpoint := parseProxyEndpoint(
		"Enabled: Yes\nServer: 127.0.0.1\nPort: 10880\nAuthenticated Proxy Enabled: 0\n")
	if !endpoint.Enabled || endpoint.Server != "127.0.0.1" || endpoint.Port != 10880 {
		t.Fatalf("endpoint = %+v", endpoint)
	}
	off := parseProxyEndpoint("Enabled: No\nServer: \nPort: 0\n")
	if off.Enabled || off.Server != "" || off.Port != 0 {
		t.Fatalf("off endpoint = %+v", off)
	}
}

func TestParseBypassDomains(t *testing.T) {
	if got := parseBypassDomains("There aren't any bypass domains set on Wi-Fi.\n"); len(got) != 0 {
		t.Fatalf("empty bypass = %v", got)
	}
	got := parseBypassDomains("*.local\n169.254/16\n")
	if len(got) != 2 || got[0] != "*.local" {
		t.Fatalf("bypass = %v", got)
	}
}

func TestRestoreCommands(t *testing.T) {
	entry := darwinServiceProxy{
		Service: "Wi-Fi",
		Web:     darwinProxyEndpoint{Enabled: true, Server: "10.0.0.1", Port: 3128},
	}
	commands := restoreCommands(entry)
	// web set+on, secure off, socks off, bypass clear.
	if len(commands) != 5 {
		t.Fatalf("commands = %v", commands)
	}
	if commands[0][0] != "-setwebproxy" || commands[1][2] != "on" ||
		commands[2][2] != "off" || commands[4][2] != "Empty" {
		t.Fatalf("commands = %v", commands)
	}
}
