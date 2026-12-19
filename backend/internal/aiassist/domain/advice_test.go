package domain_test

import (
	"strings"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

func TestAdvise(t *testing.T) {
	const note = "Nota de catálogo: conserva el comprobante."
	const basis = "LISR 25, 103"
	const legend = "Leyenda del catálogo"

	tests := []struct {
		name       string
		facts      domain.AdviceFacts
		verdict    domain.AdviceVerdict
		reasons    []string
		conditions []string
	}{
		{
			name:    "unknown deductibility value is uncertain, never deductible",
			facts:   domain.AdviceFacts{Deductibility: "renamed_value", HasCFDI: true},
			verdict: domain.VerdictUncertain,
			reasons: []string{"No pude evaluar este gasto con el catálogo. Elige la categoría en el formulario o consulta a tu contador."},
		},
		{
			name:       "deductible with standard conditions",
			facts:      domain.AdviceFacts{Deductibility: "deductible", DefaultDeductible: true, HasCFDI: true, CategoryName: "Software", LegalBasis: basis, Legend: legend},
			verdict:    domain.VerdictDeductible,
			reasons:    []string{"El gasto corresponde a una categoría deducible en tu régimen y cuenta con CFDI."},
			conditions: []string{"Conserva el CFDI y el comprobante de pago."},
		},
		{
			name:       "partial with catalog note and electronic payment condition",
			facts:      domain.AdviceFacts{Deductibility: "partially_deductible", HasCFDI: true, ElectronicPaymentOnly: true, Note: note},
			verdict:    domain.VerdictPartial,
			reasons:    []string{"Sólo una parte de este gasto es deducible o tiene topes.", note},
			conditions: []string{"Conserva el CFDI y el comprobante de pago.", "Págalo con tarjeta, transferencia o monedero electrónico."},
		},
		{
			name:    "low confidence takes precedence and drops the guessed category's note and basis",
			facts:   domain.AdviceFacts{Deductibility: "deductible", Classified: &domain.Classification{Confidence: 0.59}, Note: note, LegalBasis: basis, Legend: legend},
			verdict: domain.VerdictUncertain,
			reasons: []string{"No estoy seguro de la categoría de este gasto. Elige la categoría en el formulario para una respuesta más precisa."},
		},
		{
			name:       "confidence threshold is inclusive",
			facts:      domain.AdviceFacts{Deductibility: "deductible", HasCFDI: true, Classified: &domain.Classification{Confidence: 0.6}},
			verdict:    domain.VerdictDeductible,
			reasons:    []string{"El gasto corresponde a una categoría deducible en tu régimen y cuenta con CFDI."},
			conditions: []string{"Conserva el CFDI y el comprobante de pago."},
		},
		{
			name:    "RESICO without creditable IVA",
			facts:   domain.AdviceFacts{Deductibility: "isr_not_applicable", RESICOPF: true},
			verdict: domain.VerdictNotDeductible,
			reasons: []string{"En RESICO tus gastos no reducen tu ISR."},
		},
		{
			name:    "RESICO with creditable IVA",
			facts:   domain.AdviceFacts{Deductibility: "isr_not_applicable", RESICOPF: true, IVACreditable: true},
			verdict: domain.VerdictNotDeductible,
			reasons: []string{"En RESICO tus gastos no reducen tu ISR, pero el IVA que pagaste sí puede acreditarse."},
		},
		{
			name:    "other ISR not applicable regime",
			facts:   domain.AdviceFacts{Deductibility: "isr_not_applicable"},
			verdict: domain.VerdictNotDeductible,
			reasons: []string{"Con este régimen este gasto no reduce tu ISR."},
		},
		{
			name:    "not deductible",
			facts:   domain.AdviceFacts{Deductibility: "not_deductible"},
			verdict: domain.VerdictNotDeductible,
			reasons: []string{"Esta categoría no es deducible en tu régimen."},
		},
		{
			name:       "missing CFDI and cash limit both apply",
			facts:      domain.AdviceFacts{Deductibility: "deductible", CashOverLimit: true, CashLimitCents: 200_000},
			verdict:    domain.VerdictNotDeductible,
			reasons:    []string{"Sin CFDI el gasto no es deducible.", "Los pagos en efectivo de más de $2,000.00 no son deducibles."},
			conditions: []string{"Pide el CFDI a tu proveedor."},
		},
		{
			name:    "electronic payment requirement reason",
			facts:   domain.AdviceFacts{Deductibility: "deductible", HasCFDI: true, CashOverLimit: true, ElectronicPaymentOnly: true},
			verdict: domain.VerdictNotDeductible,
			reasons: []string{"Este gasto sólo es deducible si lo pagas con tarjeta, transferencia o monedero electrónico."},
		},
		{
			name:    "catalog note and basis pass through verbatim",
			facts:   domain.AdviceFacts{Deductibility: "not_deductible", Note: note, LegalBasis: basis, Legend: legend},
			verdict: domain.VerdictNotDeductible,
			reasons: []string{"Esta categoría no es deducible en tu régimen.", note},
		},
		{
			name:       "caps reasons and conditions and truncates by runes",
			facts:      domain.AdviceFacts{Deductibility: "partially_deductible", HasCFDI: true, Note: strings.Repeat("ñ", 600), LegalBasis: strings.Repeat("é", 250), Legend: strings.Repeat("ø", 550), ElectronicPaymentOnly: true},
			verdict:    domain.VerdictPartial,
			reasons:    []string{"Sólo una parte de este gasto es deducible o tiene topes.", strings.Repeat("ñ", 500)},
			conditions: []string{"Conserva el CFDI y el comprobante de pago.", "Págalo con tarjeta, transferencia o monedero electrónico."},
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := domain.Advise(tt.facts)
			require.Equal(t, tt.verdict, got.Verdict)
			require.Equal(t, tt.reasons, got.Reasons)
			require.Equal(t, append([]string{}, tt.conditions...), got.Conditions)
			if got.Verdict == domain.VerdictUncertain {
				require.Empty(t, got.LegalBasis)
			} else if tt.facts.LegalBasis != "" {
				require.Equal(t, string([]rune(tt.facts.LegalBasis)[:min(200, len([]rune(tt.facts.LegalBasis)))]), got.LegalBasis)
			}
			if tt.facts.Legend != "" {
				require.Equal(t, string([]rune(tt.facts.Legend)[:min(500, len([]rune(tt.facts.Legend)))]), got.Legend)
			}
		})
	}
}
