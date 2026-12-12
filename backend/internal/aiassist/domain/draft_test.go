package domain_test

import (
	"math"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/kernel/fiscal"
)

func TestValidateDraftBoundsAndDeduplicatesHostileWarnings(t *testing.T) {
	today, err := fiscal.ParseDate("2026-12-12")
	require.NoError(t, err)
	hostile := domain.StringField{Value: strings.Repeat("x", 301), Confidence: math.NaN()}
	raw := domain.RawDraft{
		IssuedOn:  hostile,
		IssuerRFC: hostile, IssuerName: hostile, ReceiverRFC: hostile, ReceiverName: hostile,
		CFDIUUID: hostile, PaymentMethod: hostile,
		SubtotalCents:         domain.CentsField{Value: -2, Confidence: math.NaN()},
		IVACents:              domain.CentsField{Value: -2, Confidence: math.NaN()},
		ISRWithheldCents:      domain.CentsField{Value: -2, Confidence: math.NaN()},
		IVAWithheldCents:      domain.CentsField{Value: -2, Confidence: math.NaN()},
		TotalCents:            domain.CentsField{Value: -2, Confidence: math.NaN()},
		SuggestedCategoryCode: hostile,
	}
	_, warnings, _ := domain.ValidateDraft(raw, nil, today)
	require.LessOrEqual(t, len(warnings), 20)
	pairs := map[string]struct{}{}
	for _, warning := range warnings {
		key := warning.Code + "\x00" + warning.Field
		_, exists := pairs[key]
		require.False(t, exists, "warning pair must be unique: %s / %s", warning.Code, warning.Field)
		pairs[key] = struct{}{}
	}
}

func TestValidateDraftReturnsContractFieldsAndNullsInvalidSuggestions(t *testing.T) {
	today, err := fiscal.ParseDate("2026-12-12")
	require.NoError(t, err)
	raw := domain.RawDraft{
		IssuedOn:              domain.StringField{Value: "2026-12-11", Confidence: 0.9},
		IssuerRFC:             domain.StringField{Value: "GOMA800101AB6", Confidence: 0.9},
		IssuerName:            domain.StringField{Value: "Proveedor", Confidence: 0.9},
		ReceiverRFC:           domain.StringField{Value: "ABC010101AB1", Confidence: 0.9},
		ReceiverName:          domain.StringField{Value: "Cliente", Confidence: 0.9},
		CFDIUUID:              domain.StringField{Value: "550e8400-e29b-41d4-a716-446655440000", Confidence: 0.9},
		PaymentMethod:         domain.StringField{Value: "cash", Confidence: 0.9},
		SubtotalCents:         domain.CentsField{Value: 10000, Confidence: 0.9},
		IVACents:              domain.CentsField{Value: 1600, Confidence: 0.9},
		ISRWithheldCents:      domain.CentsField{Value: 0, Confidence: 0.9},
		IVAWithheldCents:      domain.CentsField{Value: 0, Confidence: 0.9},
		TotalCents:            domain.CentsField{Value: 11600, Confidence: 0.9},
		SuggestedCategoryCode: domain.StringField{Value: "unknown", Confidence: 0.9},
	}

	draft, warnings, failures := domain.ValidateDraft(raw, []string{"services"}, today)

	require.Zero(t, failures)
	require.Equal(t, "2026-12-11", *draft.IssuedOn.Value)
	require.Nil(t, draft.SuggestedCategoryCode)
	require.Empty(t, warnings)
}

func TestValidateDraftStripsControlAndBidiOverridesBeforeLengthCheck(t *testing.T) {
	today, err := fiscal.ParseDate("2026-12-12")
	require.NoError(t, err)
	value := "Proveedor\u0000\u001f\u007f\u0085\u202e\u2066Seguro\u2069"
	raw := domain.RawDraft{IssuerName: domain.StringField{Value: value, Confidence: 0.9}}

	draft, _, failures := domain.ValidateDraft(raw, nil, today)

	require.Zero(t, failures)
	require.Equal(t, "ProveedorSeguro", *draft.IssuerName.Value)
}

func TestValidateDraftCountsFailuresAndWarnsOnTotalsMismatch(t *testing.T) {
	today, err := fiscal.ParseDate("2026-12-12")
	require.NoError(t, err)
	raw := domain.RawDraft{
		IssuedOn:         domain.StringField{Value: "2026-12-13", Confidence: 0.9},
		IssuerRFC:        domain.StringField{Value: "BAD", Confidence: 0.9},
		CFDIUUID:         domain.StringField{Value: "bad", Confidence: 0.9},
		PaymentMethod:    domain.StringField{Value: "barter", Confidence: 0.9},
		SubtotalCents:    domain.CentsField{Value: 10000, Confidence: 0.9},
		IVACents:         domain.CentsField{Value: 1600, Confidence: 0.9},
		ISRWithheldCents: domain.CentsField{Value: 0, Confidence: 0.9},
		IVAWithheldCents: domain.CentsField{Value: 0, Confidence: 0.9},
		TotalCents:       domain.CentsField{Value: 9000, Confidence: 0.9},
	}

	draft, warnings, failures := domain.ValidateDraft(raw, nil, today)

	require.GreaterOrEqual(t, failures, 3)
	require.Nil(t, draft.IssuedOn.Value)
	require.Nil(t, draft.IssuerRFC.Value)
	require.Nil(t, draft.CFDIUUID.Value)
	require.Contains(t, warningCodes(warnings), "date_in_future")
	require.Contains(t, warningCodes(warnings), "totals_mismatch")
}

func TestValidateDraftValidationRules(t *testing.T) {
	today, err := fiscal.ParseDate("2026-12-12")
	require.NoError(t, err)
	base := domain.RawDraft{
		IssuedOn:              domain.StringField{Value: "2026-12-11", Confidence: 0.9},
		IssuerRFC:             domain.StringField{Value: "GOMA800101AB6", Confidence: 0.9},
		IssuerName:            domain.StringField{Value: "Proveedor", Confidence: 0.9},
		ReceiverRFC:           domain.StringField{Value: "ABC010101AB1", Confidence: 0.9},
		ReceiverName:          domain.StringField{Value: "Cliente", Confidence: 0.9},
		CFDIUUID:              domain.StringField{Value: "550e8400-e29b-41d4-a716-446655440000", Confidence: 0.9},
		PaymentMethod:         domain.StringField{Value: "transfer", Confidence: 0.9},
		SubtotalCents:         domain.CentsField{Value: 10000, Confidence: 0.9},
		IVACents:              domain.CentsField{Value: 1600, Confidence: 0.9},
		ISRWithheldCents:      domain.CentsField{Value: 0, Confidence: 0.9},
		IVAWithheldCents:      domain.CentsField{Value: 0, Confidence: 0.9},
		TotalCents:            domain.CentsField{Value: 11600, Confidence: 0.9},
		SuggestedCategoryCode: domain.StringField{Value: "services", Confidence: 0.9},
	}
	for _, tt := range []struct {
		name       string
		change     func(*domain.RawDraft)
		wantErrors int
		wantCodes  []string
		wantNull   string
	}{
		{name: "missing values become null", change: func(raw *domain.RawDraft) { raw.IssuerName = domain.StringField{} }, wantNull: "issuer_name"},
		{name: "confidence out of range fails", change: func(raw *domain.RawDraft) { raw.IssuerName.Confidence = 1.1 }, wantErrors: 1, wantCodes: []string{"low_confidence"}, wantNull: "issuer_name"},
		{name: "invalid RFC format fails and nulls value", change: func(raw *domain.RawDraft) { raw.IssuerRFC.Value = "BAD" }, wantErrors: 1, wantCodes: []string{"low_confidence"}, wantNull: "issuer_rfc"},
		{name: "RFC check digit mismatch warns", change: func(raw *domain.RawDraft) { raw.IssuerRFC.Value = "GOMA800101AB1" }, wantCodes: []string{"rfc_check_digit_mismatch"}},
		{name: "invalid UUID fails and nulls value", change: func(raw *domain.RawDraft) { raw.CFDIUUID.Value = "not-a-uuid" }, wantErrors: 1, wantCodes: []string{"low_confidence"}, wantNull: "cfdi_uuid"},
		{name: "negative amount fails and nulls", change: func(raw *domain.RawDraft) { raw.IVACents.Value = -2 }, wantErrors: 1, wantCodes: []string{"low_confidence"}, wantNull: "iva_cents"},
		{name: "invalid payment method fails and becomes null", change: func(raw *domain.RawDraft) { raw.PaymentMethod.Value = "cash-like" }, wantErrors: 1, wantCodes: []string{"low_confidence"}, wantNull: "payment_method"},
		{name: "category incierto becomes null", change: func(raw *domain.RawDraft) { raw.SuggestedCategoryCode.Value = "incierto" }, wantNull: "suggested_category_code"},
		{name: "category outside catalog becomes null", change: func(raw *domain.RawDraft) { raw.SuggestedCategoryCode.Value = "missing" }, wantNull: "suggested_category_code"},
		{name: "absent amount is null without failure", change: func(raw *domain.RawDraft) { raw.SubtotalCents = domain.CentsField{Value: -1} }, wantNull: "subtotal_cents"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			raw := base
			tt.change(&raw)
			draft, warnings, failures := domain.ValidateDraft(raw, []string{"services"}, today)
			require.Equal(t, tt.wantErrors, failures)
			codes := warningCodes(warnings)
			for _, code := range tt.wantCodes {
				require.Contains(t, codes, code)
			}
			switch tt.wantNull {
			case "issuer_name":
				require.Nil(t, draft.IssuerName.Value)
			case "issuer_rfc":
				require.Nil(t, draft.IssuerRFC.Value)
			case "cfdi_uuid":
				require.Nil(t, draft.CFDIUUID.Value)
			case "iva_cents":
				require.Nil(t, draft.IVACents.Value)
			case "payment_method":
				require.Nil(t, draft.PaymentMethod.Value)
			case "suggested_category_code":
				require.Nil(t, draft.SuggestedCategoryCode)
			case "subtotal_cents":
				require.Nil(t, draft.SubtotalCents.Value)
			}
		})
	}
}

func warningCodes(warnings []domain.Warning) []string {
	codes := make([]string, 0, len(warnings))
	for _, warning := range warnings {
		codes = append(codes, warning.Code)
	}
	return codes
}
