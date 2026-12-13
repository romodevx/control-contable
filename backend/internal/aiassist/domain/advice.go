package domain

import "unicode/utf8"

// AdviceFacts are catalog and expense facts used by the rules engine. This
// package owns the shape so the domain does not depend on expenses.
type AdviceFacts struct {
	Deductibility         string
	DefaultDeductible     bool
	HasCFDI               bool
	CashOverLimit         bool
	ElectronicPaymentOnly bool
	IVACreditable         bool
	RESICOPF              bool
	CategoryName          string
	Note                  string
	LegalBasis            string
	Legend                string
	Classified            *Classification
}

// Classification is a catalog classification suggested from untrusted text.
type Classification struct {
	//nolint:forbidigo // confidence is a normalized probability required by the advice contract.
	Confidence float64
}

// AdviceVerdict is the rules engine's user-facing verdict.
type AdviceVerdict string

const (
	// VerdictDeductible means the expense meets the rules for deduction.
	VerdictDeductible AdviceVerdict = "deducible"
	// VerdictPartial means only part of the expense may be deducted.
	VerdictPartial AdviceVerdict = "parcial"
	// VerdictNotDeductible means the expense does not reduce ISR.
	VerdictNotDeductible AdviceVerdict = "no_deducible"
	// VerdictUncertain means classification confidence is too low for advice.
	VerdictUncertain AdviceVerdict = "incierto"
)

// LowClassificationConfidence is the confidence below which a suggested
// category cannot support specific tax advice.
const LowClassificationConfidence = 0.6

// Contract text limits are Unicode characters, measured by runes.
const (
	maxAdviceReasons       = 10
	maxAdviceConditions    = 10
	maxAdviceReasonRune    = 500
	maxAdviceConditionRune = 300
	maxAdviceBasisRune     = 200
	maxAdviceLegendRune    = 500
)

const (
	reasonLowConfidence  = "No estoy seguro de la categoría de este gasto. Elige la categoría en el formulario para una respuesta más precisa."
	reasonResicoIVA      = "En RESICO tus gastos no reducen tu ISR, pero el IVA que pagaste sí puede acreditarse."
	reasonResico         = "En RESICO tus gastos no reducen tu ISR."
	reasonISRNA          = "Con este régimen este gasto no reduce tu ISR."
	reasonNotDeductible  = "Esta categoría no es deducible en tu régimen."
	reasonNoCFDI         = "Sin CFDI el gasto no es deducible."
	reasonElectronic     = "Este gasto sólo es deducible si lo pagas con tarjeta, transferencia o monedero electrónico."
	reasonCash           = "Los pagos en efectivo de más de $2,000 no son deducibles."
	reasonDeductible     = "El gasto corresponde a una categoría deducible en tu régimen y cuenta con CFDI."
	reasonPartial        = "Sólo una parte de este gasto es deducible o tiene topes."
	conditionRequestCFDI = "Pide el CFDI a tu proveedor."
	conditionKeepProof   = "Conserva el CFDI y el comprobante de pago."
	conditionElectronic  = "Págalo con tarjeta, transferencia o monedero electrónico."
)

// Advice is a fixed-template, rules-first deductibility result. Its text comes
// only from these templates and catalog fields; model prose is never accepted.
type Advice struct {
	Verdict    AdviceVerdict
	Reasons    []string
	LegalBasis string
	Conditions []string
	Legend     string
}

// Advise evaluates catalog facts and applicable requirements without using
// model-generated prose.
func Advise(f AdviceFacts) Advice {
	out := Advice{
		LegalBasis: truncateRunes(f.LegalBasis, maxAdviceBasisRune),
		Legend:     truncateRunes(f.Legend, maxAdviceLegendRune),
		Reasons:    make([]string, 0, 2),
		Conditions: make([]string, 0, 2),
	}
	if f.Classified != nil && f.Classified.Confidence < LowClassificationConfidence {
		out.Verdict = VerdictUncertain
		out.Reasons = append(out.Reasons, reasonLowConfidence)
	} else {
		adviseRules(f, &out)
	}
	if f.Note != "" {
		out.Reasons = append(out.Reasons, f.Note)
	}
	if out.Verdict == VerdictNotDeductible && !f.HasCFDI && f.Deductibility != "isr_not_applicable" && f.Deductibility != "not_deductible" {
		out.Conditions = append(out.Conditions, conditionRequestCFDI)
	}
	if out.Verdict == VerdictDeductible || out.Verdict == VerdictPartial {
		out.Conditions = append(out.Conditions, conditionKeepProof)
		if f.ElectronicPaymentOnly {
			out.Conditions = append(out.Conditions, conditionElectronic)
		}
	}
	out.Reasons = capAdvice(out.Reasons, maxAdviceReasons, maxAdviceReasonRune)
	out.Conditions = capAdvice(out.Conditions, maxAdviceConditions, maxAdviceConditionRune)
	return out
}

func adviseRules(f AdviceFacts, out *Advice) {
	switch f.Deductibility {
	case "isr_not_applicable":
		out.Verdict = VerdictNotDeductible
		if f.RESICOPF {
			if f.IVACreditable {
				out.Reasons = append(out.Reasons, reasonResicoIVA)
			} else {
				out.Reasons = append(out.Reasons, reasonResico)
			}
		} else {
			out.Reasons = append(out.Reasons, reasonISRNA)
		}
	case "not_deductible":
		out.Verdict = VerdictNotDeductible
		out.Reasons = append(out.Reasons, reasonNotDeductible)
	default:
		if !f.HasCFDI {
			out.Verdict = VerdictNotDeductible
			out.Reasons = append(out.Reasons, reasonNoCFDI)
		}
		if f.CashOverLimit {
			out.Verdict = VerdictNotDeductible
			reason := reasonCash
			if f.ElectronicPaymentOnly {
				reason = reasonElectronic
			}
			out.Reasons = append(out.Reasons, reason)
		}
		if out.Verdict != VerdictNotDeductible {
			if f.Deductibility == "partially_deductible" {
				out.Verdict = VerdictPartial
				out.Reasons = append(out.Reasons, reasonPartial)
			} else {
				out.Verdict = VerdictDeductible
				out.Reasons = append(out.Reasons, reasonDeductible)
			}
		}
	}
}

func capAdvice(values []string, count, maxRunes int) []string {
	if len(values) > count {
		values = values[:count]
	}
	out := make([]string, 0, len(values))
	for _, value := range values {
		out = append(out, truncateRunes(value, maxRunes))
	}
	return out
}

func truncateRunes(value string, maxRunes int) string {
	if utf8.RuneCountInString(value) <= maxRunes {
		return value
	}
	count := 0
	for index := range value {
		if count == maxRunes {
			return value[:index]
		}
		count++
	}
	return value
}
