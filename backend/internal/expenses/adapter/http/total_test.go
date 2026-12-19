package expenseshttp

import (
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/money"
)

func TestDocumentTotal(t *testing.T) {
	tests := []struct {
		name   string
		amount money.Cents
		iva    money.Cents
		want   money.Cents
	}{
		{name: "zero IVA", amount: 10_000, want: 10_000},
		{name: "exempt", amount: 10_000, iva: 0, want: 10_000},
		{name: "8 percent border IVA", amount: 10_000, iva: 800, want: 10_800},
		{name: "IVA; withholding is separate", amount: 10_000, iva: 1_600, want: 11_600},
		{name: "maximum schema bounded document total", amount: 99_999_999_999_999, iva: 16_000_000_000_100, want: 116_000_000_000_099},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := documentTotal(tt.amount, tt.iva)
			require.NoError(t, err)
			assert.Equal(t, tt.want, got)
		})
	}
}

func TestDocumentTotalRejectsOverflow(t *testing.T) {
	_, err := documentTotal(money.Cents(1<<63-1), money.Cents(1))
	assert.ErrorIs(t, err, money.ErrOverflow)
}
