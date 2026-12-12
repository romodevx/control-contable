package cfdixml

import (
	"errors"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

const invoice = `<cfdi:Comprobante xmlns:cfdi="http://www.sat.gob.mx/cfd/4" xmlns:tfd="http://www.sat.gob.mx/TimbreFiscalDigital" Version="4.0" Fecha="2026-04-03T12:13:14" SubTotal="123.45" Total="143.20" FormaPago="03" TipoDeComprobante="I"><cfdi:Emisor Rfc="GOMA800101AB6" Nombre="EMPRESA DEMO SA DE CV"/><cfdi:Receptor Rfc="ABC010101AB1" Nombre="CLIENTE DEMO"/><cfdi:Impuestos><cfdi:Traslados><cfdi:Traslado Impuesto="002" Importe="19.75"/></cfdi:Traslados></cfdi:Impuestos><cfdi:Complemento><tfd:TimbreFiscalDigital UUID="6F1E2D3C-4B5A-6978-9ABC-DEF012345678"/></cfdi:Complemento></cfdi:Comprobante>`

func TestParseMapsInvoice(t *testing.T) {
	draft, err := Parse(strings.NewReader(invoice))
	require.NoError(t, err)
	require.Equal(t, domain.StringField{Value: "2026-04-03", Confidence: 1}, draft.IssuedOn)
	require.Equal(t, domain.StringField{Value: "GOMA800101AB6", Confidence: 1}, draft.IssuerRFC)
	require.Equal(t, domain.StringField{Value: "EMPRESA DEMO SA DE CV", Confidence: 1}, draft.IssuerName)
	require.Equal(t, domain.StringField{Value: "ABC010101AB1", Confidence: 1}, draft.ReceiverRFC)
	require.Equal(t, domain.StringField{Value: "CLIENTE DEMO", Confidence: 1}, draft.ReceiverName)
	require.Equal(t, domain.StringField{Value: "6f1e2d3c-4b5a-6978-9abc-def012345678", Confidence: 1}, draft.CFDIUUID)
	require.Equal(t, domain.StringField{Value: "transfer", Confidence: 1}, draft.PaymentMethod)
	require.Equal(t, domain.CentsField{Value: 12345, Confidence: 1}, draft.SubtotalCents)
	require.Equal(t, domain.CentsField{Value: 1975, Confidence: 1}, draft.IVACents)
	require.Equal(t, domain.CentsField{Value: 0, Confidence: 1}, draft.ISRWithheldCents)
	require.Equal(t, domain.CentsField{Value: 0, Confidence: 1}, draft.IVAWithheldCents)
	require.Equal(t, domain.CentsField{Value: 14320, Confidence: 1}, draft.TotalCents)
	require.Equal(t, missingString(), draft.SuggestedCategoryCode)
}

func TestParserAdapterMapsCFDISentinels(t *testing.T) {
	_, err := (Parser{}).Parse([]byte("<broken"))
	require.ErrorIs(t, err, domain.ErrUnsupportedFile)
	_, err = (Parser{}).Parse([]byte(strings.Repeat("x", MaxBytes+1)))
	require.ErrorIs(t, err, domain.ErrPayloadTooLarge)
}

func TestParseOptionalTimbreAndIVA(t *testing.T) {
	xml := strings.Replace(invoice, ` xmlns:tfd="http://www.sat.gob.mx/TimbreFiscalDigital"`, "", 1)
	xml = strings.Replace(xml, `<cfdi:Impuestos><cfdi:Traslados><cfdi:Traslado Impuesto="002" Importe="19.75"/></cfdi:Traslados></cfdi:Impuestos>`, "", 1)
	xml = strings.Replace(xml, `<cfdi:Complemento><tfd:TimbreFiscalDigital UUID="6F1E2D3C-4B5A-6978-9ABC-DEF012345678"/></cfdi:Complemento>`, "", 1)
	draft, err := Parse(strings.NewReader(xml))
	require.NoError(t, err)
	require.Equal(t, missingString(), draft.CFDIUUID)
	require.Equal(t, domain.CentsField{Value: 0, Confidence: 1}, draft.IVACents)
}

func TestParseWithholdingsAndRounding(t *testing.T) {
	xml := strings.Replace(invoice, `SubTotal="123.45" Total="143.20"`, `SubTotal="1.234567" Total="2.345678"`, 1)
	xml = strings.Replace(xml, `Importe="19.75"`, `Importe="0.005"`, 1)
	xml = strings.Replace(xml, `</cfdi:Impuestos>`, `<cfdi:Retenciones><cfdi:Retencion Impuesto="001" Importe="0.105"/><cfdi:Retencion Impuesto="002" Importe="0.205"/></cfdi:Retenciones></cfdi:Impuestos>`, 1)
	draft, err := Parse(strings.NewReader(xml))
	require.NoError(t, err)
	require.Equal(t, int64(123), draft.SubtotalCents.Value)
	require.Equal(t, int64(235), draft.TotalCents.Value)
	require.Equal(t, int64(1), draft.IVACents.Value)
	require.Equal(t, int64(11), draft.ISRWithheldCents.Value)
	require.Equal(t, int64(21), draft.IVAWithheldCents.Value)
}

func TestParseIgnoresConceptTaxesAndBoundsRootTaxSums(t *testing.T) {
	//nolint:misspell // CFDI element names are defined in Spanish by the XML format.
	conceptTax := `<cfdi:Conceptos><cfdi:Concepto><cfdi:Impuestos><cfdi:Traslados><cfdi:Traslado Impuesto="002" Importe="999.99"/></cfdi:Traslados></cfdi:Impuestos></cfdi:Concepto></cfdi:Conceptos>`
	xml := strings.Replace(invoice, `<cfdi:Emisor`, conceptTax+`<cfdi:Emisor`, 1)
	draft, err := Parse(strings.NewReader(xml))
	require.NoError(t, err)
	require.Equal(t, int64(1975), draft.IVACents.Value)

	taxes := `<cfdi:Impuestos><cfdi:Traslados>` + strings.Repeat(`<cfdi:Traslado Impuesto="002" Importe="0.01"/>`, maxTaxItems+1) + `</cfdi:Traslados></cfdi:Impuestos>`
	tooMany := strings.Replace(invoice, `<cfdi:Impuestos><cfdi:Traslados><cfdi:Traslado Impuesto="002" Importe="19.75"/></cfdi:Traslados></cfdi:Impuestos>`, taxes, 1)
	_, err = Parse(strings.NewReader(tooMany))
	require.ErrorIs(t, err, ErrNotCFDI)

	maxCents := `<cfdi:Traslado Impuesto="002" Importe="92233720368547758.07"/>`
	overflowTaxes := `<cfdi:Impuestos><cfdi:Traslados>` + maxCents + `<cfdi:Traslado Impuesto="002" Importe="0.01"/></cfdi:Traslados></cfdi:Impuestos>`
	overflow := strings.Replace(invoice, `<cfdi:Impuestos><cfdi:Traslados><cfdi:Traslado Impuesto="002" Importe="19.75"/></cfdi:Traslados></cfdi:Impuestos>`, overflowTaxes, 1)
	_, err = Parse(strings.NewReader(overflow))
	require.ErrorIs(t, err, ErrNotCFDI)
}

func TestParseRejectsInvalidDocuments(t *testing.T) {
	deep := `<cfdi:Comprobante xmlns:cfdi="http://www.sat.gob.mx/cfd/4" Version="4.0" Fecha="2026-04-03T12:13:14" SubTotal="1" Total="1">` + strings.Repeat(`<x>`, MaxDepth) + strings.Repeat(`</x>`, MaxDepth) + `</cfdi:Comprobante>`
	cases := []struct {
		name, xml string
		want      error
	}{
		{"version 3.3", strings.Replace(invoice, `Version="4.0"`, `Version="3.3"`, 1), ErrNotCFDI},
		{"non CFDI root", `<root/>`, ErrNotCFDI},
		{"malformed", `<cfdi:Comprobante`, ErrNotCFDI},
		{"doctype", `<!DOCTYPE x [<!ENTITY e "secret">]>` + invoice, ErrNotCFDI},
		{"depth", deep, ErrNotCFDI},
		{"negative amount", strings.Replace(invoice, `SubTotal="123.45"`, `SubTotal="-1.00"`, 1), ErrNotCFDI},
		{"malformed amount", strings.Replace(invoice, `Total="143.20"`, `Total="14.2.0"`, 1), ErrNotCFDI},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			_, err := Parse(strings.NewReader(tc.xml))
			require.ErrorIs(t, err, tc.want)
			require.NotContains(t, err.Error(), "GOMA800101AB6")
			require.NotContains(t, err.Error(), "EMPRESA DEMO")
		})
	}
	_, err := Parse(strings.NewReader(strings.Repeat("x", MaxBytes+1)))
	require.ErrorIs(t, err, ErrTooLarge)
}

func TestParsePaymentMethodMapping(t *testing.T) {
	cases := []struct{ code, want string }{{"01", "cash"}, {"02", "check"}, {"03", "transfer"}, {"04", "card_credit"}, {"28", "card_debit"}, {"05", "e_wallet"}, {"06", "e_wallet"}, {"77", "other"}, {"99", ""}, {"", ""}}
	for _, tc := range cases {
		t.Run(tc.code, func(t *testing.T) {
			xml := strings.Replace(invoice, `FormaPago="03"`, `FormaPago="`+tc.code+`"`, 1)
			draft, err := Parse(strings.NewReader(xml))
			require.NoError(t, err)
			if tc.want == "" {
				require.Equal(t, missingString(), draft.PaymentMethod)
				return
			}
			require.Equal(t, domain.StringField{Value: tc.want, Confidence: 1}, draft.PaymentMethod)
		})
	}
}

func TestParseDoesNotExposeDocumentValuesInErrors(t *testing.T) {
	secret := strings.Replace(invoice, `Total="143.20"`, `Total="LEAK-SECRET"`, 1)
	_, err := Parse(strings.NewReader(secret))
	require.True(t, errors.Is(err, ErrNotCFDI))
	require.NotContains(t, err.Error(), "LEAK-SECRET")
	require.NotContains(t, err.Error(), "GOMA800101AB6")
}
