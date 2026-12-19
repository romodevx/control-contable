// Package domain contains provider-independent AI-assisted capture types.
package domain

import "errors"

// DocumentKind is a supported image or document media type.
type DocumentKind string

const (
	// DocumentJPEG is a JPEG image.
	DocumentJPEG DocumentKind = "image/jpeg"
	// DocumentPNG is a PNG image.
	DocumentPNG DocumentKind = "image/png"
	// DocumentPDF is a PDF document.
	DocumentPDF DocumentKind = "application/pdf"
	// DocumentXML is an XML document.
	DocumentXML DocumentKind = "application/xml"
)

// Document is held in memory only; callers must not persist or log its bytes.
type Document struct {
	Kind  DocumentKind
	Bytes []byte
}

// StringField carries an extracted string and its confidence.
type StringField struct {
	Value      string  `json:"value"`
	Confidence float64 `json:"confidence"` //nolint:forbidigo // provider confidence is a required [0,1] decimal.
}

// CentsField carries an extracted amount in integer centavos and its confidence.
// A missing amount is represented by Value=-1 and Confidence=0.
type CentsField struct {
	Value      int64   `json:"value"`
	Confidence float64 `json:"confidence"` //nolint:forbidigo // provider confidence is a required [0,1] decimal.
}

// RawDraft is the untrusted model extraction, before fiscal validation.
type RawDraft struct {
	IssuedOn              StringField `json:"issued_on"`
	IssuerRFC             StringField `json:"issuer_rfc"`
	IssuerName            StringField `json:"issuer_name"`
	ReceiverRFC           StringField `json:"receiver_rfc"`
	ReceiverName          StringField `json:"receiver_name"`
	CFDIUUID              StringField `json:"cfdi_uuid"`
	PaymentMethod         StringField `json:"payment_method"`
	SubtotalCents         CentsField  `json:"subtotal_cents"`
	IVACents              CentsField  `json:"iva_cents"`
	ISRWithheldCents      CentsField  `json:"isr_withheld_cents"`
	IVAWithheldCents      CentsField  `json:"iva_withheld_cents"`
	TotalCents            CentsField  `json:"total_cents"`
	SuggestedCategoryCode StringField `json:"suggested_category_code"`
}

// Usage is the provider-reported token usage for one call.
type Usage struct {
	Model               string
	InputTokens         int64
	OutputTokens        int64
	CacheReadTokens     int64
	CacheCreationTokens int64
}

// ModelPrice stores micro-USD per million tokens.
type ModelPrice struct {
	Input      int64
	Output     int64
	CacheRead  int64
	CacheWrite int64
}

// PriceTable is supplied by runtime configuration/infra; missing models cost zero.
type PriceTable map[string]ModelPrice

// CostMicroUSD returns cost rounded up to the next micro-USD. It uses integer
// arithmetic to avoid floating-point drift.
func CostMicroUSD(usage Usage, prices PriceTable) int64 {
	price, ok := prices[usage.Model]
	if !ok {
		return 0
	}
	numerator := usage.InputTokens*price.Input + usage.OutputTokens*price.Output + usage.CacheReadTokens*price.CacheRead + usage.CacheCreationTokens*price.CacheWrite
	if numerator <= 0 {
		return 0
	}
	return (numerator + 999_999) / 1_000_000
}

// CostReservationMicroUSD estimates one bounded call with integer pricing. The
// input estimate is charged at the higher of normal-input and cache-write price.
func CostReservationMicroUSD(model string, prices PriceTable, inputTokens, maxOutputTokens int64) int64 {
	price, ok := prices[model]
	if !ok || inputTokens < 0 || maxOutputTokens < 0 {
		return 0
	}
	usage := Usage{Model: model, OutputTokens: maxOutputTokens}
	if price.CacheWrite > price.Input {
		usage.CacheCreationTokens = inputTokens
	} else {
		usage.InputTokens = inputTokens
	}
	return CostMicroUSD(usage, prices)
}

var (
	// ErrUnsupportedFile means the bytes are not a supported document.
	ErrUnsupportedFile = errors.New("aiassist: unsupported file")
	// ErrPayloadTooLarge means a document exceeds its size or page limit.
	ErrPayloadTooLarge = errors.New("aiassist: payload too large")
	// ErrNotReadable means the provider could not return a usable extraction.
	ErrNotReadable = errors.New("aiassist: document not readable")
	// ErrRefused means the provider refused to process the request.
	ErrRefused = errors.New("aiassist: provider refused request")
	// ErrUnavailable means the provider cannot currently serve requests.
	ErrUnavailable = errors.New("aiassist: provider unavailable")
	// ErrProviderMisconfigured means provider credentials or permissions need operator action.
	ErrProviderMisconfigured = errors.New("aiassist: provider misconfigured")
)
