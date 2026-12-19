package textnorm

import "testing"

func TestNormalizeText(t *testing.T) {
	tests := []struct {
		name  string
		input string
		want  string
	}{
		{name: "Spanish accents", input: "Ñandú y pingüino", want: "nandu y pinguino"},
		{name: "decomposed accents", input: "Cafe\u0301", want: "cafe"},
		{name: "mixed case", input: "ACTIVIDAD EconÓmica", want: "actividad economica"},
		{name: "tabs and newlines", input: " Uno\tDOS\nTres  ", want: "uno dos tres"},
		{name: "combining mark outside basic combining block", input: "a\u1ab0", want: "a"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := NormalizeText(tt.input); got != tt.want {
				t.Errorf("NormalizeText(%q) = %q, want %q", tt.input, got, tt.want)
			}
		})
	}
}
