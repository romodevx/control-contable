package usecase_test

import (
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/expenses/domain"
	"github.com/romodevx/control-contable/backend/internal/expenses/usecase"
	"github.com/romodevx/control-contable/backend/internal/kernel/fiscal"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
)

func TestAdviceFacts(t *testing.T) {
	tests := []struct {
		name      string
		regime    fiscal.RegimeCode
		category  domain.CategoryCode
		payment   domain.PaymentMethod
		totalPaid int64
		archived  bool
		readOnly  bool
		wantHint  domain.Hint
		wantCash  bool
		wantIVA   bool
		wantNote  string
		wantError string
		wantField string
	}{
		{name: "happy path", regime: fiscal.RegimeBusiness, category: "software", payment: domain.PaymentCardDebit, totalPaid: 580_00, wantHint: domain.Hint{Deductibility: domain.Deductible, DefaultDeductible: true}, wantIVA: true},
		{name: "regime not held", regime: fiscal.RegimeRESICO, category: "software", payment: domain.PaymentCardDebit, totalPaid: 580_00, wantError: "regime_not_active", wantField: "regime"},
		{name: "unknown payment method", regime: fiscal.RegimeBusiness, category: "software", payment: "bitcoin", totalPaid: 580_00, wantError: "invalid", wantField: "payment_method"},
		{name: "missing payment method", regime: fiscal.RegimeBusiness, category: "software", payment: "", totalPaid: 580_00, wantError: "required", wantField: "payment_method"},
		{name: "unknown category", regime: fiscal.RegimeBusiness, category: "unknown", payment: domain.PaymentCardDebit, totalPaid: 580_00, wantError: "unknown_category", wantField: "category_code"},
		{name: "cash total exceeds dated limit", regime: fiscal.RegimeBusiness, category: "software", payment: domain.PaymentCash, totalPaid: 2_001_00, wantHint: domain.Hint{Deductibility: domain.Deductible, DefaultDeductible: true}, wantCash: true},
		{name: "combustible cash requires electronic payment", regime: fiscal.RegimeBusiness, category: "combustible", payment: domain.PaymentCash, totalPaid: 100_00, wantHint: domain.Hint{Deductibility: domain.Deductible, DefaultDeductible: true}, wantCash: true, wantNote: "Sólo deducible si lo pagas con tarjeta"},
		{name: "606 blind 35 predial remains deductible", regime: fiscal.RegimeRent, category: "predial", payment: domain.PaymentCardDebit, totalPaid: 100_00, wantHint: domain.Hint{Deductibility: domain.Deductible, DefaultDeductible: true}, wantIVA: true},
		{name: "606 blind 35 other category does not lower ISR", regime: fiscal.RegimeRent, category: "mantenimiento", payment: domain.PaymentCardDebit, totalPaid: 100_00, wantHint: domain.Hint{Deductibility: domain.ISRNotApplicable}},
		{name: "626 PF", regime: fiscal.RegimeRESICO, category: "software", payment: domain.PaymentCardDebit, totalPaid: 100_00, wantHint: domain.Hint{Deductibility: domain.ISRNotApplicable}, wantIVA: true, wantNote: "En RESICO tus gastos no reducen tu ISR"},
		{name: "archived taxpayer remains readable", regime: fiscal.RegimeBusiness, category: "software", payment: domain.PaymentCardDebit, totalPaid: 580_00, archived: true, wantHint: domain.Hint{Deductibility: domain.Deductible, DefaultDeductible: true}, wantIVA: true},
		{name: "read-only user may query", regime: fiscal.RegimeBusiness, category: "software", payment: domain.PaymentCardDebit, totalPaid: 580_00, readOnly: true, wantHint: domain.Hint{Deductibility: domain.Deductible, DefaultDeductible: true}, wantIVA: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			h := newHarness(t)
			h.access.readOnly = tt.readOnly
			if tt.regime == fiscal.RegimeRESICO && tt.wantError == "" {
				h.taxpayers.byID[taxpayerA].regimes = append(h.taxpayers.byID[taxpayerA].regimes, hold{code: fiscal.RegimeRESICO, start: "2022-01"})
			}
			if tt.archived {
				h.taxpayers.byID[taxpayerA].archived = true
			}
			got, err := h.uc.AdviceFacts(t.Context(), usecase.AdviceFactsInput{
				UserID: userA, TaxpayerID: taxpayerA, Regime: tt.regime, Category: tt.category,
				TotalPaid: tt.totalPaid, PaymentMethod: tt.payment, HasCFDI: true, PaidOn: date(t, "2026-09-12"),
			})
			if tt.wantError != "" {
				require.Error(t, err)
				var apiErr *apperr.Error
				require.ErrorAs(t, err, &apiErr)
				require.Len(t, apiErr.Fields, 1)
				require.Equal(t, tt.wantField, apiErr.Fields[0].Field)
				require.Equal(t, tt.wantError, apiErr.Fields[0].Code)
				return
			}
			require.NoError(t, err)
			require.Equal(t, tt.category, got.Category)
			require.NotEmpty(t, got.CategoryName)
			require.NotEmpty(t, got.LegalBasis)
			require.Equal(t, tt.wantHint, got.Hint)
			require.Equal(t, tt.wantCash, got.CashOverLimit)
			require.Equal(t, tt.wantNote, got.Note)
			require.Equal(t, tt.wantIVA, got.IVACreditable)
			require.Equal(t, domain.Legend, got.Legend)
			require.EqualValues(t, 200_000, got.CashLimitCents)
			require.Equal(t, []string{"ro"}, h.tx.modes)
		})
	}
}

func TestAdviceCategoriesValidatesContext(t *testing.T) {
	for _, tt := range []struct {
		name      string
		regime    fiscal.RegimeCode
		paidOn    string
		wantCode  string
		wantField string
	}{
		{name: "valid context", regime: fiscal.RegimeBusiness, paidOn: "2026-09-12"},
		{name: "regime not held", regime: fiscal.RegimeRESICO, paidOn: "2026-09-12", wantCode: "regime_not_active", wantField: "regime"},
		{name: "date outside parameters", regime: fiscal.RegimeBusiness, paidOn: "2020-01-01", wantCode: "out_of_range", wantField: "paid_on"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			h := newHarness(t)
			_, err := h.uc.AdviceCategories(t.Context(), usecase.AdviceContextInput{
				UserID: userA, TaxpayerID: taxpayerA, Regime: tt.regime, PaidOn: date(t, tt.paidOn),
			})
			if tt.wantCode == "" {
				require.NoError(t, err)
				require.Equal(t, []string{"ro"}, h.tx.modes)
				return
			}
			var apiErr *apperr.Error
			require.ErrorAs(t, err, &apiErr)
			require.Equal(t, tt.wantCode, apiErr.Fields[0].Code)
			require.Equal(t, tt.wantField, apiErr.Fields[0].Field)
		})
	}
}

func TestAdviceCategoriesReturnsRegimeRulesInCatalogOrder(t *testing.T) {
	h := newHarness(t)
	paidOn := date(t, "2026-09-12")
	codes, err := h.uc.AdviceCategories(t.Context(), usecase.AdviceContextInput{UserID: userA, TaxpayerID: taxpayerA, Regime: fiscal.RegimeBusiness, PaidOn: paidOn})
	require.NoError(t, err)
	want := []domain.CategoryCode{"software", "papeleria", "combustible", "restaurantes", "gastos_personales", "predial", "mantenimiento", "servicios_profesionales"}
	require.Equal(t, want, codes)
	require.Equal(t, []string{"ro"}, h.tx.modes)

	h.taxpayers.byID[taxpayerA].regimes = append(h.taxpayers.byID[taxpayerA].regimes, hold{code: fiscal.RegimeRESICO, start: "2022-01"})
	resico, err := h.uc.AdviceCategories(t.Context(), usecase.AdviceContextInput{UserID: userA, TaxpayerID: taxpayerA, Regime: fiscal.RegimeRESICO, PaidOn: paidOn})
	require.NoError(t, err)
	require.Equal(t, want, resico)

	rent, err := h.uc.AdviceCategories(t.Context(), usecase.AdviceContextInput{UserID: userA, TaxpayerID: taxpayerA, Regime: fiscal.RegimeRent, PaidOn: paidOn})
	require.NoError(t, err)
	require.Equal(t, want, rent)

	_, err = h.uc.AdviceCategories(t.Context(), usecase.AdviceContextInput{UserID: userA, TaxpayerID: taxpayerA, Regime: fiscal.RegimeRESICO, PaidOn: date(t, "2020-01-01")})
	var apiErr *apperr.Error
	require.ErrorAs(t, err, &apiErr)
	require.Equal(t, "out_of_range", apiErr.Fields[0].Code)

	h.taxpayers.byID[taxpayerA].regimes = append(h.taxpayers.byID[taxpayerA].regimes, hold{code: "999", start: "2026-01"})
	_, err = h.uc.AdviceCategories(t.Context(), usecase.AdviceContextInput{UserID: userA, TaxpayerID: taxpayerA, Regime: "999", PaidOn: paidOn})
	require.ErrorIs(t, err, errCategoryStore)
}
