package conf

import (
	"runtime"
	"testing"
)

func TestSocketConfigBuildCarriesDialModeOnWindows(t *testing.T) {
	if runtime.GOOS != "windows" {
		t.Skip("NotDev dialMode socket implementation is Windows-only")
	}
	for _, mode := range []string{"oob.0", "oob.0,0", "ttl.10"} {
		built, err := (&SocketConfig{DialMode: mode}).Build()
		if err != nil {
			t.Fatalf("%q: %v", mode, err)
		}
		found := false
		for _, option := range built.CustomSockopt {
			if option.System == "notdev-internal" && option.Network == "dialmode" && option.Value == mode {
				found = true
				break
			}
		}
		if !found {
			t.Errorf("%q was not carried into the runtime SocketConfig", mode)
		}
	}
}

func TestSocketConfigBuildRejectsUnsupportedDecoyOnWindows(t *testing.T) {
	if runtime.GOOS != "windows" {
		t.Skip("NotDev dialMode socket implementation is Windows-only")
	}
	if _, err := (&SocketConfig{DialMode: "Decoy222.auto.chatgpt.com"}).Build(); err == nil {
		t.Fatal("Decoy222 must be rejected on Windows")
	}
}
