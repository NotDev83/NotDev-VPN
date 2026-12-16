package xray

import "testing"

func TestSelectedOutboundProbeURL(t *testing.T) {
	const defaultURL = "https://www.gstatic.com/generate_204"
	tests := []struct {
		name string
		urls []string
		want string
	}{
		{name: "default when no override is supplied", want: defaultURL},
		{name: "default when override is empty", urls: []string{""}, want: defaultURL},
		{name: "trim selected URL", urls: []string{"  https://ping.example.test/check  "}, want: "https://ping.example.test/check"},
		{name: "use first selected URL", urls: []string{"https://first.example.test", "https://second.example.test"}, want: "https://first.example.test"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := selectedOutboundProbeURL(tt.urls); got != tt.want {
				t.Fatalf("selectedOutboundProbeURL(%v) = %q, want %q", tt.urls, got, tt.want)
			}
		})
	}
}
