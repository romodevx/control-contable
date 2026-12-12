package domain

import (
	"math"
	"slices"
	"strings"
	"unicode"

	"github.com/romodevx/control-contable/backend/internal/kernel/fiscal"
)

// DraftString mirrors the API's nullable string suggestion and confidence.
type DraftString struct {
	Value      *string `json:"value"`
	Confidence float64 `json:"confidence"` //nolint:forbidigo // confidence is a contract decimal in [0,1].
}

// DraftCents mirrors the API's nullable centavos suggestion and confidence.
type DraftCents struct {
	Value      *int64  `json:"value"`
	Confidence float64 `json:"confidence"` //nolint:forbidigo // confidence is a contract decimal in [0,1].
}

// DraftDate mirrors the API's nullable calendar date and confidence.
type DraftDate struct {
	Value      *string `json:"value"`
	Confidence float64 `json:"confidence"` //nolint:forbidigo // confidence is a contract decimal in [0,1].
}

// Draft contains validated, nullable extraction fields.
type Draft struct {
	IssuedOn              DraftDate   `json:"issued_on"`
	IssuerRFC             DraftString `json:"issuer_rfc"`
	IssuerName            DraftString `json:"issuer_name"`
	ReceiverRFC           DraftString `json:"receiver_rfc"`
	ReceiverName          DraftString `json:"receiver_name"`
	CFDIUUID              DraftString `json:"cfdi_uuid"`
	PaymentMethod         DraftString `json:"payment_method"`
	SubtotalCents         DraftCents  `json:"subtotal_cents"`
	IVACents              DraftCents  `json:"iva_cents"`
	ISRWithheldCents      DraftCents  `json:"isr_withheld_cents"`
	IVAWithheldCents      DraftCents  `json:"iva_withheld_cents"`
	TotalCents            DraftCents  `json:"total_cents"`
	SuggestedCategoryCode *string     `json:"suggested_category_code"`
}

// Warning is a contract DocumentDraftWarning. Code values are restricted to WarningCode.
type Warning struct {
	Code    string `json:"code"`
	Field   string `json:"field,omitempty"`
	Message string `json:"message"`
}

const (
	warningLowConfidence  = "low_confidence"
	warningDateInFuture   = "date_in_future"
	warningTotalsMismatch = "totals_mismatch"
	warningRFCCheckDigit  = "rfc_check_digit_mismatch"
)

var validPaymentMethods = []string{"cash", "transfer", "card_debit", "card_credit", "check", "e_wallet", "other"}

// ValidateDraft converts untrusted fields into nullable API values. failures counts
// invalid non-empty suggestions; warnings contain only contract warning codes.
func ValidateDraft(raw RawDraft, catalog []string, today fiscal.Date) (Draft, []Warning, int) {
	cleanRawDraftStrings(&raw)
	var draft Draft
	warnings := make([]Warning, 0)
	warningKeys := make(map[struct{ code, field string }]struct{})
	failures := 0
	addWarning := func(code, field, message string) {
		key := struct{ code, field string }{code, field}
		if len(warnings) == 20 {
			return
		}
		if _, exists := warningKeys[key]; exists {
			return
		}
		warningKeys[key] = struct{}{}
		warnings = append(warnings, Warning{Code: code, Field: field, Message: message})
	}
	validateConfidence := func(confidence float64, field string) bool { //nolint:forbidigo // confidence is a contract decimal in [0,1].
		if math.IsNaN(confidence) || math.IsInf(confidence, 0) || confidence < 0 || confidence > 1 {
			failures++
			addWarning(warningLowConfidence, field, "Revisa este dato de la factura.")
			return false
		}
		return true
	}
	validateString := func(input StringField, field string) DraftString {
		confidenceOK := validateConfidence(input.Confidence, field)
		if input.Value == "" || input.Confidence == 0 || !confidenceOK || len([]rune(input.Value)) > 300 {
			if len([]rune(input.Value)) > 300 {
				failures++
				addWarning(warningLowConfidence, field, "Revisa este dato de la factura.")
			}
			return DraftString{Confidence: safeConfidence(input.Confidence)}
		}
		value := input.Value
		return DraftString{Value: &value, Confidence: input.Confidence}
	}
	validateCents := func(input CentsField, field string) DraftCents {
		confidenceOK := validateConfidence(input.Confidence, field)
		if input.Value == -1 || input.Confidence == 0 || !confidenceOK {
			return DraftCents{Confidence: safeConfidence(input.Confidence)}
		}
		if input.Value < 0 || input.Value > 99_999_999_999_999 {
			failures++
			addWarning(warningLowConfidence, field, "Revisa este importe de la factura.")
			return DraftCents{Confidence: safeConfidence(input.Confidence)}
		}
		value := input.Value
		return DraftCents{Value: &value, Confidence: input.Confidence}
	}

	draft.IssuedOn = validateDate(raw.IssuedOn, today, validateConfidence, addWarning, &failures)
	draft.IssuerRFC = validateRFC(raw.IssuerRFC, "issuer_rfc", validateString, addWarning, &failures)
	draft.IssuerName = validateString(raw.IssuerName, "issuer_name")
	draft.ReceiverRFC = validateRFC(raw.ReceiverRFC, "receiver_rfc", validateString, addWarning, &failures)
	draft.ReceiverName = validateString(raw.ReceiverName, "receiver_name")
	draft.CFDIUUID = validateUUID(raw.CFDIUUID, validateString, addWarning, &failures)
	draft.PaymentMethod = validatePaymentMethod(raw.PaymentMethod, validateString, addWarning, &failures)
	draft.SubtotalCents = validateCents(raw.SubtotalCents, "subtotal_cents")
	draft.IVACents = validateCents(raw.IVACents, "iva_cents")
	draft.ISRWithheldCents = validateCents(raw.ISRWithheldCents, "isr_withheld_cents")
	draft.IVAWithheldCents = validateCents(raw.IVAWithheldCents, "iva_withheld_cents")
	draft.TotalCents = validateCents(raw.TotalCents, "total_cents")
	validateTotals(draft, addWarning, &failures)
	draft.SuggestedCategoryCode = validateCategory(raw.SuggestedCategoryCode, catalog, validateConfidence)
	return draft, warnings, failures
}

func cleanRawDraftStrings(raw *RawDraft) {
	fields := []*StringField{
		&raw.IssuedOn, &raw.IssuerRFC, &raw.IssuerName, &raw.ReceiverRFC,
		&raw.ReceiverName, &raw.CFDIUUID, &raw.PaymentMethod, &raw.SuggestedCategoryCode,
	}
	for _, field := range fields {
		field.Value = strings.Map(func(r rune) rune {
			if unicode.IsControl(r) || isBidiOverride(r) {
				return -1
			}
			return r
		}, field.Value)
	}
}

func isBidiOverride(r rune) bool {
	return r >= '\u202a' && r <= '\u202e' || r >= '\u2066' && r <= '\u2069'
}

func safeConfidence(value float64) float64 { //nolint:forbidigo // confidence is a contract decimal in [0,1].
	if math.IsNaN(value) || math.IsInf(value, 0) || value < 0 || value > 1 {
		return 0
	}
	return value
}

func validateDate(input StringField, today fiscal.Date, validateConfidence func(float64, string) bool, addWarning func(string, string, string), failures *int) DraftDate { //nolint:forbidigo // confidence is a contract decimal in [0,1].
	confidenceOK := validateConfidence(input.Confidence, "issued_on")
	if input.Value == "" || input.Confidence == 0 || !confidenceOK {
		return DraftDate{Confidence: safeConfidence(input.Confidence)}
	}
	date, err := fiscal.ParseDate(input.Value)
	if err != nil {
		*failures++
		addWarning(warningLowConfidence, "issued_on", "Revisa la fecha de la factura.")
		return DraftDate{Confidence: input.Confidence}
	}
	if date.After(today) {
		*failures++
		addWarning(warningDateInFuture, "issued_on", "La fecha de la factura está en el futuro.")
		return DraftDate{Confidence: input.Confidence}
	}
	return DraftDate{Value: &input.Value, Confidence: input.Confidence}
}

func validateRFC(input StringField, field string, validateString func(StringField, string) DraftString, addWarning func(string, string, string), failures *int) DraftString {
	validated := validateString(input, field)
	if validated.Value == nil {
		return validated
	}
	value, valid, digitMatches := fiscal.NormalizeRFC(*validated.Value)
	if !valid {
		*failures++
		addWarning(warningLowConfidence, field, "Revisa el RFC de la factura.")
		return DraftString{Confidence: validated.Confidence}
	}
	if !digitMatches {
		addWarning(warningRFCCheckDigit, field, "Revisa el RFC; la homoclave no coincide con el dígito verificador.")
	}
	validated.Value = &value
	return validated
}

func validateUUID(input StringField, validateString func(StringField, string) DraftString, addWarning func(string, string, string), failures *int) DraftString {
	validated := validateString(input, "cfdi_uuid")
	if validated.Value == nil {
		return validated
	}
	uuid, err := fiscal.ParseCFDIUUID(*validated.Value)
	if err != nil {
		*failures++
		addWarning(warningLowConfidence, "cfdi_uuid", "Revisa el folio fiscal de la factura.")
		return DraftString{Confidence: validated.Confidence}
	}
	value := uuid.String()
	return DraftString{Value: &value, Confidence: validated.Confidence}
}

func validatePaymentMethod(input StringField, validateString func(StringField, string) DraftString, addWarning func(string, string, string), failures *int) DraftString {
	validated := validateString(input, "payment_method")
	if validated.Value == nil || slices.Contains(validPaymentMethods, *validated.Value) {
		return validated
	}
	*failures++
	addWarning(warningLowConfidence, "payment_method", "Revisa el método de pago de la factura.")
	return DraftString{Confidence: validated.Confidence}
}

func validateTotals(draft Draft, addWarning func(string, string, string), failures *int) {
	fields := []*DraftCents{&draft.SubtotalCents, &draft.IVACents, &draft.ISRWithheldCents, &draft.IVAWithheldCents, &draft.TotalCents}
	for _, field := range fields {
		if field.Value == nil {
			return
		}
	}
	calculated := *draft.SubtotalCents.Value + *draft.IVACents.Value - *draft.ISRWithheldCents.Value - *draft.IVAWithheldCents.Value
	if calculated-*draft.TotalCents.Value > 100 || *draft.TotalCents.Value-calculated > 100 {
		*failures++
		addWarning(warningTotalsMismatch, "total_cents", "Los valores de la factura no coinciden.")
	}
}

func validateCategory(input StringField, catalog []string, validateConfidence func(float64, string) bool) *string { //nolint:forbidigo // confidence is a contract decimal in [0,1].
	if !validateConfidence(input.Confidence, "suggested_category_code") || input.Value == "" || input.Confidence == 0 || input.Value == "incierto" || !slices.Contains(catalog, input.Value) {
		return nil
	}
	value := strings.Clone(input.Value)
	return &value
}
