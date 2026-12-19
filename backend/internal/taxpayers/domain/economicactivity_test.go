package domain_test

import (
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/taxpayers/domain"
)

func TestNewEconomicActivity_normalizesAndRejectsInvisibleCharacters(t *testing.T) {
	tests := []struct {
		name    string
		label   string
		want    string
		wantErr error
	}{
		{name: "trim and NFC", label: "  Cafe\u0301  ", want: "Café"},
		{name: "zero width", label: "a\u200Bb", wantErr: domain.ErrActivityInvisible},
		{name: "joiner", label: "a\u200Db", wantErr: domain.ErrActivityInvisible},
		{name: "bidi", label: "a\u202Eb", wantErr: domain.ErrActivityInvisible},
		{name: "isolate", label: "a\u2066b", wantErr: domain.ErrActivityInvisible},
		{name: "soft hyphen", label: "a\u00adb", wantErr: domain.ErrActivityInvisible},
		{name: "bom", label: "a\ufeffb", wantErr: domain.ErrActivityInvisible},
		{name: "line separator", label: "a\u2028b", wantErr: domain.ErrActivityInvisible},
		{name: "paragraph separator", label: "a\u2029b", wantErr: domain.ErrActivityInvisible},
		{name: "only spaces", label: "   ", wantErr: domain.ErrInvalidActivity},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			activity, err := domain.NewEconomicActivity("621", tt.label)
			if tt.wantErr != nil {
				require.ErrorIs(t, err, tt.wantErr)
				return
			}
			require.NoError(t, err)
			require.Equal(t, tt.want, activity.Label())
			require.Equal(t, "621", activity.Code())
		})
	}
}

func TestSanitizeEconomicActivityLabelUsesValueObjectRules(t *testing.T) {
	label, err := domain.SanitizeEconomicActivityLabel("  Disen\u0303o web  ")
	require.NoError(t, err)
	require.Equal(t, "Diseño web", label)
	_, err = domain.SanitizeEconomicActivityLabel("Diseño\u200b web")
	require.ErrorIs(t, err, domain.ErrActivityInvisible)
}
