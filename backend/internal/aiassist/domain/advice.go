package domain

import (
	"strconv"
	"time"
	"unicode/utf8"
)

// AdviceFacts are catalog and expense facts used by the rules engine. This
// package owns the shape so the domain does not depend on expenses.
type AdviceFacts struct {
	Deductibility         Deductibility
	DefaultDeductible     bool
	HasCFDI               bool
	CashOverLimit         bool
	CashLimitCents        int64
	ElectronicPaymentOnly bool
	IVACreditable         bool
	RESICOPF              bool
	CategoryName          string
	Note                  string
	LegalBasis            string
	Legend                string
	Classified            *Classification
}

// Deductibility is a catalog rule's hint for the payer (MODULE-expenses
// §2.2), resolved by the expenses module.
type Deductibility string

// The catalog's deductibility hints.
const (
	DeductibilityFull          Deductibility = "deductible"
	DeductibilityPartial       Deductibility = "partially_deductible"
	DeductibilityNone          Deductibility = "not_deductible"
	DeductibilityISRNotApplies Deductibility = "isr_not_applicable"
)

// Classification is a catalog classification suggested from untrusted text.
type Classification struct {
	//nolint:forbidigo // confidence is a normalized probability required by the advice contract.
	Confidence float64
}

// AdviceVerdict is the rules engine's user-facing verdict.
type AdviceVerdict string

// ActivityLink is the structured model's assessment of expense relevance.
type ActivityLink string

// GroundingCitation binds a model-selected passage to candidate text and its active DB row.
type GroundingCitation struct {
	ID          string
	ContentHash string
}

// ValidFor accepts only a request candidate that still resolves to identical active content.
func (c GroundingCitation) ValidFor(isCandidate, resolvesInActiveVersion bool, storedHash string) bool {
	return c.ID != "" && c.ContentHash != "" && isCandidate && resolvesInActiveVersion && c.ContentHash == storedHash
}

const (
	// ActivityRelated means the expense appears related to the taxpayer's activity.
	ActivityRelated ActivityLink = "related"
	// ActivityUnrelated means the expense appears unrelated to the taxpayer's activity.
	ActivityUnrelated ActivityLink = "unrelated"
	// ActivityUnclear means the model could not determine whether the expense is related.
	ActivityUnclear ActivityLink = "unclear"
	// ActivityNotEvaluated means no activity relationship was evaluated.
	ActivityNotEvaluated ActivityLink = "not_evaluated"
)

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

// ApplyActivityLink allows only a downgrade to uncertainty.
func ApplyActivityLink(verdict AdviceVerdict, activityLink ActivityLink) AdviceVerdict {
	if (verdict == VerdictDeductible || verdict == VerdictPartial) && (activityLink == ActivityUnrelated || activityLink == ActivityUnclear) {
		return VerdictUncertain
	}
	return verdict
}

// WithoutBasis downgrades advice when no legal passage is available in force.
func WithoutBasis(verdict AdviceVerdict, candidateCount int) AdviceVerdict {
	if candidateCount == 0 && (verdict == VerdictDeductible || verdict == VerdictPartial) {
		return VerdictUncertain
	}
	return verdict
}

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
	reasonUnknownRule    = "No pude evaluar este gasto con el catálogo. Elige la categoría en el formulario o consulta a tu contador."
	reasonLowConfidence  = "No estoy seguro de la categoría de este gasto. Elige la categoría en el formulario para una respuesta más precisa."
	reasonResicoIVA      = "En RESICO tus gastos no reducen tu ISR, pero el IVA que pagaste sí puede acreditarse."
	reasonResico         = "En RESICO tus gastos no reducen tu ISR."
	reasonISRNA          = "Con este régimen este gasto no reduce tu ISR."
	reasonNotDeductible  = "Esta categoría no es deducible en tu régimen."
	reasonNoCFDI         = "Sin CFDI el gasto no es deducible."
	reasonElectronic     = "Este gasto sólo es deducible si lo pagas con tarjeta, transferencia o monedero electrónico."
	reasonCashPrefix     = "Los pagos en efectivo de más de "
	reasonDeductible     = "El gasto corresponde a una categoría deducible en tu régimen y cuenta con CFDI."
	reasonPartial        = "Sólo una parte de este gasto es deducible o tiene topes."
	conditionRequestCFDI = "Pide el CFDI a tu proveedor."
	conditionKeepProof   = "Conserva el CFDI y el comprobante de pago."
	conditionElectronic  = "Págalo con tarjeta, transferencia o monedero electrónico."
)

// Advice is a fixed-template, rules-first deductibility result. Its text comes
// only from these templates and catalog fields; model prose is never accepted.
type Advice struct {
	Verdict       AdviceVerdict
	Reasons       []string
	LegalBasis    string
	Conditions    []string
	Legend        string
	Citations     []LegalCitation
	CorpusVersion *string
	ActivityLink  *ActivityLink
}

// LegalCitation contains citation fields rendered from a verified database passage.
type LegalCitation struct {
	ID          string
	Document    string
	Reference   string
	Excerpt     string
	OfficialURL string
	PublishedOn time.Time
	Origin      string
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
		// The guessed category is not trusted: show none of its catalog text.
		out.LegalBasis = ""
		out.Verdict = VerdictUncertain
		out.Reasons = append(out.Reasons, reasonLowConfidence)
		return out
	}
	adviseRules(f, &out)
	if f.Note != "" {
		out.Reasons = append(out.Reasons, f.Note)
	}
	if out.Verdict == VerdictNotDeductible && !f.HasCFDI && f.Deductibility != DeductibilityISRNotApplies && f.Deductibility != DeductibilityNone {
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
	case DeductibilityISRNotApplies:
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
	case DeductibilityNone:
		out.Verdict = VerdictNotDeductible
		out.Reasons = append(out.Reasons, reasonNotDeductible)
	case DeductibilityFull, DeductibilityPartial:
		adviseDeductible(f, out)
	default:
		out.Verdict = VerdictUncertain
		out.Reasons = append(out.Reasons, reasonUnknownRule)
	}
}

// adviseDeductible applies the CFDI and cash requirements to a category
// that may lower ISR.
func adviseDeductible(f AdviceFacts, out *Advice) {
	if !f.HasCFDI {
		out.Verdict = VerdictNotDeductible
		out.Reasons = append(out.Reasons, reasonNoCFDI)
	}
	if f.CashOverLimit {
		out.Verdict = VerdictNotDeductible
		out.Reasons = append(out.Reasons, cashReason(f))
	}
	switch {
	case out.Verdict == VerdictNotDeductible:
	case f.Deductibility == DeductibilityPartial:
		out.Verdict = VerdictPartial
		out.Reasons = append(out.Reasons, reasonPartial)
	default:
		out.Verdict = VerdictDeductible
		out.Reasons = append(out.Reasons, reasonDeductible)
	}
}

func cashReason(f AdviceFacts) string {
	if f.ElectronicPaymentOnly {
		return reasonElectronic
	}
	return reasonCashPrefix + formatCentsMXN(f.CashLimitCents) + " no son deducibles."
}

func formatCentsMXN(cents int64) string {
	whole, fraction := cents/100, cents%100
	digits := strconv.FormatInt(whole, 10)
	for index := len(digits) - 3; index > 0; index -= 3 {
		digits = digits[:index] + "," + digits[index:]
	}
	return "$" + digits + "." + strconv.FormatInt(fraction+100, 10)[1:]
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
