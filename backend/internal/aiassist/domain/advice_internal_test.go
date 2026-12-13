package domain

import (
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
)

func TestCapAdvice(t *testing.T) {
	values := make([]string, 12)
	for i := range values {
		values[i] = strings.Repeat("ñ", 4)
	}

	tests := []struct {
		name      string
		maxCount  int
		maxRunes  int
		wantCount int
		wantValue string
	}{
		{name: "reasons cap", maxCount: maxAdviceReasons, maxRunes: maxAdviceReasonRune, wantCount: 10, wantValue: strings.Repeat("ñ", 4)},
		{name: "conditions cap and rune truncation", maxCount: maxAdviceConditions, maxRunes: 3, wantCount: 10, wantValue: strings.Repeat("ñ", 3)},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := capAdvice(values, tt.maxCount, tt.maxRunes)
			require.Len(t, got, tt.wantCount)
			require.Equal(t, tt.wantValue, got[0])
		})
	}
}
