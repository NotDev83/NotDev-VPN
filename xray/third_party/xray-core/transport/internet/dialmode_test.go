package internet

import "testing"

func TestParseNotDevDialModePresets(t *testing.T) {
	tests := []struct {
		value string
		oob   []byte
		ttl   []byte
	}{
		{value: "default"},
		{value: "oob.0", oob: []byte{0}},
		{value: "oob.0,0", oob: []byte{0, 0}},
		{value: "ttl.10", ttl: []byte{10}},
	}
	for _, test := range tests {
		options, err := parseNotDevDialMode(test.value)
		if err != nil {
			t.Fatalf("%q: %v", test.value, err)
		}
		if options == nil {
			if len(test.oob)+len(test.ttl) != 0 {
				t.Fatalf("%q: expected options, got nil", test.value)
			}
			continue
		}
		if len(options.oob) != len(test.oob) || len(options.ttl) != len(test.ttl) {
			t.Fatalf("%q: unexpected option lengths: %+v", test.value, options)
		}
		for i, step := range options.oob {
			if step.v != test.oob[i] {
				t.Errorf("%q: oob[%d]=%d, want %d", test.value, i, step.v, test.oob[i])
			}
		}
		for i, step := range options.ttl {
			if step.v != test.ttl[i] {
				t.Errorf("%q: ttl[%d]=%d, want %d", test.value, i, step.v, test.ttl[i])
			}
		}
	}
}

func TestParseNotDevDialModeRejectsUnsupportedPresets(t *testing.T) {
	for _, value := range []string{"unknown", "oob.256", "ttl.0", "Decoy222.auto.chatgpt.com"} {
		if _, err := parseNotDevDialMode(value); err == nil {
			t.Errorf("%q should be rejected", value)
		}
	}
}
