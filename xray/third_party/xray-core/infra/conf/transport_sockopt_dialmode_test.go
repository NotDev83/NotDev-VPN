package conf

import (
	"runtime"
	"testing"

	"github.com/xtls/xray-core/transport/internet"
	"google.golang.org/protobuf/proto"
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
		encoded, err := proto.Marshal(built)
		if err != nil {
			t.Fatalf("%q: marshal: %v", mode, err)
		}
		var restored internet.SocketConfig
		if err := proto.Unmarshal(encoded, &restored); err != nil {
			t.Fatalf("%q: unmarshal: %v", mode, err)
		}
		foundAfterSerialization := false
		for _, option := range restored.CustomSockopt {
			if option.System == "notdev-internal" && option.Network == "dialmode" && option.Value == mode {
				foundAfterSerialization = true
				break
			}
		}
		if !foundAfterSerialization {
			t.Errorf("%q did not survive SocketConfig serialization", mode)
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
