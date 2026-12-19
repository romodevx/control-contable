package postgres

import (
	"strings"
	"testing"
)

func TestValidateCPAReference(t *testing.T) {
	tests := []struct {
		name    string
		value   string
		wantErr bool
	}{
		{name: "trimmed printable reference", value: "  CPA-2027:folio/18  "},
		{name: "empty", value: " ", wantErr: true},
		{name: "too long", value: strings.Repeat("A", 201), wantErr: true},
		{name: "control character", value: "CPA-1\nforged", wantErr: true},
		{name: "unsafe shell punctuation", value: "CPA-1;DROP", wantErr: true},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			err := ValidateCPAReference(test.value)
			if (err != nil) != test.wantErr {
				t.Fatalf("ValidateCPAReference(%q) error = %v, wantErr %t", test.value, err, test.wantErr)
			}
		})
	}
}
