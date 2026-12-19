// Package cfdixml parses trusted-format CFDI 4.0 XML into AI-assist draft fields.
package cfdixml

import (
	"bytes"
	"encoding/xml"
	"errors"
	"io"
	"math"
	"strconv"
	"strings"
	"time"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

const (
	// MaxBytes is the maximum accepted XML document size.
	MaxBytes = 1 << 20
	// MaxDepth is the maximum accepted XML element nesting depth.
	MaxDepth          = 32
	maxTaxItems       = 100
	cfdiNS            = "http://www.sat.gob.mx/cfd/4"
	tfdNS             = "http://www.sat.gob.mx/TimbreFiscalDigital"
	centsPerUnit      = 100
	maxFractionDigits = 6
	ivaCode           = "002"
	isrCode           = "001"
	incomeType        = "I"
)

var (
	// ErrNotCFDI indicates malformed XML or a document outside the supported CFDI 4.0 profile.
	ErrNotCFDI = errors.New("cfdixml: not a valid CFDI 4.0")
	// ErrTooLarge indicates that the input exceeds MaxBytes.
	ErrTooLarge = errors.New("cfdixml: document exceeds size limit")
)

type element struct{ space, local string }

var (
	rootTraslados   = []element{{cfdiNS, "Comprobante"}, {cfdiNS, "Impuestos"}, {cfdiNS, "Traslados"}}
	rootRetenciones = []element{{cfdiNS, "Comprobante"}, {cfdiNS, "Impuestos"}, {cfdiNS, "Retenciones"}}
	complemento     = []element{{cfdiNS, "Comprobante"}, {cfdiNS, "Complemento"}}
)

type parser struct {
	draft                 domain.RawDraft
	stack                 []element
	iva, isr, ivaWithheld int64
	items                 int
	rootSeen, rootClosed  bool
}

// Parse reads and validates one CFDI 4.0 XML document without retaining its contents.
func Parse(r io.Reader) (domain.RawDraft, error) {
	data, err := io.ReadAll(io.LimitReader(r, MaxBytes+1))
	if err != nil {
		return domain.RawDraft{}, ErrNotCFDI
	}
	if len(data) > MaxBytes {
		return domain.RawDraft{}, ErrTooLarge
	}
	return newParser().decode(data)
}

func newParser() *parser {
	return &parser{draft: domain.RawDraft{
		IssuedOn: missingString(), IssuerRFC: missingString(), IssuerName: missingString(),
		ReceiverRFC: missingString(), ReceiverName: missingString(), CFDIUUID: missingString(),
		PaymentMethod: missingString(), SuggestedCategoryCode: missingString(),
		SubtotalCents: missingCents(), IVACents: missingCents(), ISRWithheldCents: missingCents(),
		IVAWithheldCents: missingCents(), TotalCents: missingCents(),
	}, stack: make([]element, 0, MaxDepth)}
}

func (p *parser) decode(data []byte) (domain.RawDraft, error) {
	decoder := xml.NewDecoder(bytes.NewReader(data))
	decoder.Strict = true
	for {
		token, tokenErr := decoder.Token()
		if errors.Is(tokenErr, io.EOF) {
			break
		}
		if tokenErr != nil {
			return domain.RawDraft{}, ErrNotCFDI
		}
		switch value := token.(type) {
		case xml.Directive:
			return domain.RawDraft{}, ErrNotCFDI
		case xml.StartElement:
			if len(p.stack) >= MaxDepth {
				return domain.RawDraft{}, ErrNotCFDI
			}
			if err := p.start(value); err != nil {
				return domain.RawDraft{}, err
			}
		case xml.EndElement:
			if err := p.end(value); err != nil {
				return domain.RawDraft{}, err
			}
		}
	}
	return p.finish()
}

func (p *parser) start(value xml.StartElement) error {
	if len(p.stack) == 0 {
		if err := p.root(value); err != nil {
			return err
		}
	} else if err := p.child(value); err != nil {
		return err
	}
	p.stack = append(p.stack, element{value.Name.Space, value.Name.Local})
	return nil
}

func (p *parser) child(value xml.StartElement) error {
	if value.Name.Space == cfdiNS {
		return p.taxLine(value)
	}
	if value.Name.Space == tfdNS {
		return p.timbre(value)
	}
	return nil
}

func (p *parser) root(value xml.StartElement) error {
	if !validRoot(value, p.rootSeen) {
		return ErrNotCFDI
	}
	p.rootSeen = true
	if raw := attr(value, "Fecha"); raw != "" {
		parsed, err := time.Parse("2006-01-02T15:04:05", raw)
		if err != nil {
			return ErrNotCFDI
		}
		p.draft.IssuedOn = stringField(parsed.Format("2006-01-02"))
	}
	var err error
	if p.draft.SubtotalCents, err = optionalCents(value, "SubTotal"); err != nil {
		return ErrNotCFDI
	}
	if p.draft.TotalCents, err = optionalCents(value, "Total"); err != nil {
		return ErrNotCFDI
	}
	if method := paymentMethod(attr(value, "FormaPago")); method != "" {
		p.draft.PaymentMethod = stringField(method)
	}
	return nil
}

func validRoot(value xml.StartElement, seen bool) bool {
	return !seen && value.Name.Space == cfdiNS && value.Name.Local == "Comprobante" &&
		attr(value, "Version") == "4.0" && attr(value, "TipoDeComprobante") == incomeType
}

func (p *parser) taxLine(value xml.StartElement) error {
	path := p.at(rootTraslados...)
	if path && value.Name.Local == "Traslado" && attr(value, "Impuesto") == ivaCode {
		return p.addTax(value, &p.iva)
	}
	if p.at(rootRetenciones...) && value.Name.Local == "Retencion" {
		return p.withholding(value)
	}
	if len(p.stack) == 1 && value.Name.Local == "Emisor" {
		p.draft.IssuerRFC, p.draft.IssuerName = optionalAttr(value, "Rfc"), optionalAttr(value, "Nombre")
	}
	if len(p.stack) == 1 && value.Name.Local == "Receptor" {
		p.draft.ReceiverRFC, p.draft.ReceiverName = optionalAttr(value, "Rfc"), optionalAttr(value, "Nombre")
	}
	return nil
}

func (p *parser) addTax(value xml.StartElement, total *int64) error {
	p.items++
	if p.items > maxTaxItems {
		return ErrNotCFDI
	}
	amount, err := decimalCents(attr(value, "Importe"))
	if err != nil || addOverflow(*total, amount) {
		return ErrNotCFDI
	}
	*total += amount
	return nil
}

func (p *parser) withholding(value xml.StartElement) error {
	code := attr(value, "Impuesto")
	if code != isrCode && code != ivaCode {
		return nil
	}
	target := &p.ivaWithheld
	if code == isrCode {
		target = &p.isr
	}
	return p.addTax(value, target)
}

func (p *parser) timbre(value xml.StartElement) error {
	if !p.at(complemento...) || value.Name.Local != "TimbreFiscalDigital" {
		return nil
	}
	if uuid := attr(value, "UUID"); uuid != "" {
		p.draft.CFDIUUID = stringField(strings.ToLower(uuid))
	}
	return nil
}

func (p *parser) at(path ...element) bool {
	if len(p.stack) != len(path) {
		return false
	}
	for index := range path {
		if p.stack[index] != path[index] {
			return false
		}
	}
	return true
}

func (p *parser) end(value xml.EndElement) error {
	if len(p.stack) == 0 || p.stack[len(p.stack)-1] != (element{value.Name.Space, value.Name.Local}) {
		return ErrNotCFDI
	}
	p.stack = p.stack[:len(p.stack)-1]
	if len(p.stack) == 0 {
		p.rootClosed = true
	}
	return nil
}

func (p *parser) finish() (domain.RawDraft, error) {
	if !p.rootSeen || !p.rootClosed || len(p.stack) != 0 {
		return domain.RawDraft{}, ErrNotCFDI
	}
	p.draft.IVACents, p.draft.ISRWithheldCents, p.draft.IVAWithheldCents = centsField(p.iva), centsField(p.isr), centsField(p.ivaWithheld)
	return p.draft, nil
}

func attr(start xml.StartElement, name string) string {
	for _, attribute := range start.Attr {
		if attribute.Name.Space == "" && attribute.Name.Local == name {
			return attribute.Value
		}
	}
	return ""
}

func optionalAttr(start xml.StartElement, name string) domain.StringField {
	if value := attr(start, name); value != "" {
		return stringField(value)
	}
	return missingString()
}

func optionalCents(start xml.StartElement, name string) (domain.CentsField, error) {
	value := attr(start, name)
	if value == "" {
		return missingCents(), nil
	}
	amount, err := decimalCents(value)
	if err != nil {
		return domain.CentsField{}, err
	}
	return centsField(amount), nil
}

func paymentMethod(code string) string {
	switch code {
	case "01":
		return "cash"
	case "02":
		return "check"
	case "03":
		return "transfer"
	case "04":
		return "card_credit"
	case "28":
		return "card_debit"
	case "05", "06":
		return "e_wallet"
	case "", "99":
		return ""
	default:
		return "other"
	}
}

func decimalCents(value string) (int64, error) {
	if value == "" || strings.HasPrefix(value, "-") || strings.HasPrefix(value, "+") {
		return 0, ErrNotCFDI
	}
	parts := strings.Split(value, ".")
	if len(parts) > 2 || parts[0] == "" || len(parts) == 2 && (len(parts[1]) == 0 || len(parts[1]) > maxFractionDigits) {
		return 0, ErrNotCFDI
	}
	for _, part := range parts {
		if !digitsOnly(part) {
			return 0, ErrNotCFDI
		}
	}
	whole, err := strconv.ParseInt(parts[0], 10, 64)
	if err != nil || whole > math.MaxInt64/centsPerUnit {
		return 0, ErrNotCFDI
	}
	fraction := ""
	if len(parts) == 2 {
		fraction = parts[1]
	}
	if len(fraction) < 3 {
		fraction += strings.Repeat("0", 3-len(fraction))
	}
	cents := int64(0)
	if len(fraction) >= 2 {
		cents = int64(fraction[0]-'0')*10 + int64(fraction[1]-'0')
	}
	if whole > (math.MaxInt64-cents)/centsPerUnit {
		return 0, ErrNotCFDI
	}
	result := whole*centsPerUnit + cents
	if len(fraction) >= 3 && fraction[2] >= '5' {
		if result == math.MaxInt64 {
			return 0, ErrNotCFDI
		}
		result++
	}
	return result, nil
}

func digitsOnly(value string) bool {
	for _, digit := range value {
		if digit < '0' || digit > '9' {
			return false
		}
	}
	return true
}

func addOverflow(left, right int64) bool { return right > math.MaxInt64-left }
func stringField(value string) domain.StringField {
	return domain.StringField{Value: value, Confidence: 1}
}
func centsField(value int64) domain.CentsField { return domain.CentsField{Value: value, Confidence: 1} }
func missingString() domain.StringField        { return domain.StringField{} }
func missingCents() domain.CentsField          { return domain.CentsField{Value: -1} }
