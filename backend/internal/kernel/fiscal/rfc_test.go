package fiscal_test

import (
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/kernel/fiscal"
)

func TestValidateRFCChecksShapeAndCheckDigit(t *testing.T) {
	for _, tt := range []struct {
		name         string
		raw          string
		valid        bool
		digitMatches bool
	}{
		{name: "valid digit", raw: "GOMA800101AB6", valid: true, digitMatches: true},
		{name: "mismatched digit", raw: "GOMA800101AB1", valid: true},
		{name: "enye in name", raw: "ÑAA800101AB1", valid: true},
		{name: "bad shape", raw: "BAD"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			valid, digitMatches := fiscal.ValidateRFC(tt.raw)
			require.Equal(t, tt.valid, valid)
			require.Equal(t, tt.digitMatches, digitMatches)
		})
	}
}

func TestNormalizeRFCTrimsAndUppercasesEnye(t *testing.T) {
	normalized, valid, _ := fiscal.NormalizeRFC("  ñaa800101ab1  ")
	require.True(t, valid)
	require.Equal(t, "ÑAA800101AB1", normalized)
}

func TestNormalizeRFCNormalizesDecomposedEnye(t *testing.T) {
	normalized, valid, _ := fiscal.NormalizeRFC("n\u0303aa800101ab1")
	require.True(t, valid)
	require.Equal(t, "ÑAA800101AB1", normalized)
}
