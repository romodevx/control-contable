package domain

import "testing"

func TestNormalizeText(t *testing.T) {
	tests := []struct {
		name string
		in   string
		want string
	}{
		{name: "fold accents and lowercase", in: "  DEDUCCIÓN   ESTRICTAMENTE\nINDISPENSABLE ", want: "deduccion estrictamente indispensable"},
		{name: "remove combining accent", in: "deduccio\u0301n", want: "deduccion"},
		{name: "empty remains empty", in: " \t\n ", want: ""},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := NormalizeText(tt.in); got != tt.want {
				t.Fatalf("NormalizeText(%q) = %q, want %q", tt.in, got, tt.want)
			}
		})
	}
}
