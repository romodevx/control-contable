// Package gen creates deterministic, entirely synthetic invoice evaluation fixtures.
//
//go:generate go run ../../../../cmd/aieval/gen -seed 23023 -dir ../testdata
package gen

import (
	"bytes"
	"encoding/json"
	"fmt"
	"image"
	"image/color"
	"image/draw"
	"image/jpeg"
	"image/png"
	"math"
	"math/rand"
	"os"
	"path/filepath"
	"strings"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

// Case contains one synthetic document and its expected extraction.
type Case struct {
	ID, Kind, Extension string
	Document            []byte
	Truth               domain.RawDraft
	TruthJSON           []byte
}

// Generate returns 30 deterministic cases for a seed.
func Generate(seed int64) ([]Case, error) {
	rng := rand.New(rand.NewSource(seed)) // #nosec G404 -- cryptographic unpredictability would break reproducible synthetic fixtures.
	cases := make([]Case, 0, 30)
	for i := 0; i < 30; i++ {
		raw := draftFor(i, rng)
		kind := "clean"
		extension := ".png"
		if i%4 == 1 {
			kind, extension = "photo", ".jpg"
		}
		if i%10 == 9 {
			kind, extension = "pdf", ".pdf"
		}
		if i%7 == 6 {
			kind, extension = "receipt", ".jpg"
		}
		canvas := renderInvoice(raw, i)
		var document []byte
		switch kind {
		case "pdf":
			var jpegBytes bytes.Buffer
			if err := jpeg.Encode(&jpegBytes, canvas, &jpeg.Options{Quality: 82}); err != nil {
				return nil, err
			}
			document = makePDF(jpegBytes.Bytes(), canvas.Bounds().Dx(), canvas.Bounds().Dy())
		case "photo", "receipt":
			photo := makePhoto(canvas, rng)
			var out bytes.Buffer
			if err := jpeg.Encode(&out, photo, &jpeg.Options{Quality: 55 + rng.Intn(20)}); err != nil {
				return nil, err
			}
			document = out.Bytes()
		default:
			var out bytes.Buffer
			if err := png.Encode(&out, canvas); err != nil {
				return nil, err
			}
			document = out.Bytes()
		}
		id := fmt.Sprintf("invoice-%02d", i+1)
		truthJSON, err := marshalTruth(id, kind, raw)
		if err != nil {
			return nil, err
		}
		cases = append(cases, Case{ID: id, Kind: kind, Extension: extension, Document: document, Truth: raw, TruthJSON: truthJSON})
	}
	return cases, nil
}

// Write generates and writes the reproducible fixture set.
func Write(dir string, seed int64) error {
	cases, err := Generate(seed)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(dir, 0o755); err != nil { // #nosec G301 -- generated public test fixtures need readable directories in the repository.
		return err
	}
	for _, c := range cases {
		if err := os.WriteFile(filepath.Join(dir, c.ID+c.Extension), c.Document, 0o644); err != nil { // #nosec G306 -- fixture documents are non-sensitive repository test data.
			return err
		}
		if err := os.WriteFile(filepath.Join(dir, c.ID+".truth.json"), c.TruthJSON, 0o644); err != nil { // #nosec G306 -- fixture truths are non-sensitive repository test data.
			return err
		}
	}
	return nil
}

func draftFor(i int, rng *rand.Rand) domain.RawDraft {
	providers := []string{"GOMA800101AB6", "ABC010101AB1", "XAXX010101000"}
	providerNames := []string{"PROVEEDOR DEMO SA DE CV", "SERVICIOS FICTICIOS SA", "COMERCIALIZADORA PRUEBA SA DE CV"}
	base := int64(100_00 + rng.Intn(8_000_00))
	iva := base * 16 / 100
	isr, ivaHeld := int64(0), int64(0)
	if i%5 == 2 {
		isr = base * 10 / 100
	}
	if i%5 == 3 {
		ivaHeld = base * 2 / 3
	}
	total := base + iva - isr - ivaHeld
	if i%11 == 4 {
		total += 1
	} // one-cent edge case
	if i%13 == 7 {
		total -= 100
	} // total exactly at the validation tolerance boundary
	date := fmt.Sprintf("2026-%02d-%02d", 1+rng.Intn(11), 1+rng.Intn(28))
	method := []string{"transfer", "card_credit", "cash", "other"}[i%4]
	raw := domain.RawDraft{
		IssuedOn: str(date), IssuerRFC: str(providers[i%len(providers)]), IssuerName: str(providerNames[i%len(providerNames)]),
		ReceiverRFC: str("XAXX010101000"), ReceiverName: str("CLIENTE DEMO PUBLICO EN GENERAL"), CFDIUUID: str(makeUUID(rng)), PaymentMethod: str(method),
		SubtotalCents: cents(base), IVACents: cents(iva), ISRWithheldCents: cents(isr), IVAWithheldCents: cents(ivaHeld), TotalCents: cents(total),
	}
	if i%7 == 6 || i%10 == 8 {
		raw.IssuerRFC = domain.StringField{}
		raw.ReceiverRFC = domain.StringField{}
		raw.CFDIUUID = domain.StringField{}
	}
	if i%7 == 6 {
		raw.SubtotalCents = cents(base)
		raw.IVACents = domain.CentsField{Value: -1}
		raw.ISRWithheldCents = domain.CentsField{Value: -1}
		raw.IVAWithheldCents = domain.CentsField{Value: -1}
	}
	return raw
}

func str(v string) domain.StringField { return domain.StringField{Value: v, Confidence: 0.99} }
func cents(v int64) domain.CentsField { return domain.CentsField{Value: v, Confidence: 0.99} }
func makeUUID(rng *rand.Rand) string {
	b := make([]byte, 16)
	_, _ = rng.Read(b)
	b[6] = b[6]&0x0f | 0x40
	b[8] = b[8]&0x3f | 0x80
	return fmt.Sprintf("%08x-%04x-%04x-%04x-%012x", b[0:4], b[4:6], b[6:8], b[8:10], b[10:16])
}

type truth struct {
	ID     string         `json:"id"`
	Kind   string         `json:"kind"`
	Fields map[string]any `json:"fields"`
}

func marshalTruth(id, kind string, d domain.RawDraft) ([]byte, error) {
	nullableString := func(f domain.StringField) any {
		if f.Value == "" {
			return nil
		}
		return f.Value
	}
	nullableCents := func(f domain.CentsField) any {
		if f.Value < 0 {
			return nil
		}
		return f.Value
	}
	fields := map[string]any{
		"issued_on": nullableString(d.IssuedOn), "issuer_rfc": nullableString(d.IssuerRFC), "issuer_name": nullableString(d.IssuerName),
		"receiver_rfc": nullableString(d.ReceiverRFC), "receiver_name": nullableString(d.ReceiverName), "cfdi_uuid": nullableString(d.CFDIUUID),
		"payment_method": nullableString(d.PaymentMethod), "subtotal_cents": nullableCents(d.SubtotalCents), "iva_cents": nullableCents(d.IVACents),
		"isr_withheld_cents": nullableCents(d.ISRWithheldCents), "iva_withheld_cents": nullableCents(d.IVAWithheldCents), "total_cents": nullableCents(d.TotalCents),
	}
	b, err := json.MarshalIndent(truth{ID: id, Kind: kind, Fields: fields}, "", "  ")
	return append(b, '\n'), err
}

func renderInvoice(d domain.RawDraft, index int) *image.RGBA {
	const width, height = 900, 1200
	img := image.NewRGBA(image.Rect(0, 0, width, height))
	draw.Draw(img, img.Bounds(), &image.Uniform{C: color.White}, image.Point{}, draw.Src)
	text(img, 45, 55, "FACTURA / RECIBO DEMOSTRATIVO", color.RGBA{24, 54, 82, 255}, 3)
	text(img, 45, 105, "UUID: "+d.CFDIUUID.Value, black, 2)
	text(img, 45, 155, "EMISOR: "+d.IssuerName.Value, black, 2)
	text(img, 45, 195, "RFC: "+display(d.IssuerRFC.Value), black, 2)
	text(img, 45, 265, "CLIENTE: "+d.ReceiverName.Value, black, 2)
	text(img, 45, 305, "RFC: "+display(d.ReceiverRFC.Value), black, 2)
	text(img, 45, 375, "FECHA: "+d.IssuedOn.Value+"   PAGO: "+d.PaymentMethod.Value, black, 2)
	text(img, 45, 470, "CONCEPTO  SERVICIO FICTICIO DE PRUEBA", black, 2)
	text(img, 45, 560, fmt.Sprintf("SUBTOTAL: $%.2f", float64(d.SubtotalCents.Value)/100), black, 2)
	text(img, 45, 610, fmt.Sprintf("IVA: $%.2f", float64(d.IVACents.Value)/100), black, 2)
	text(img, 45, 660, fmt.Sprintf("ISR RETENIDO: $%.2f", float64(d.ISRWithheldCents.Value)/100), black, 2)
	text(img, 45, 710, fmt.Sprintf("IVA RETENIDO: $%.2f", float64(d.IVAWithheldCents.Value)/100), black, 2)
	text(img, 45, 790, fmt.Sprintf("TOTAL: $%.2f", float64(d.TotalCents.Value)/100), color.RGBA{24, 54, 82, 255}, 3)
	text(img, 45, 1040, fmt.Sprintf("DOCUMENTO SINTETICO %02d - SIN VALIDEZ FISCAL", index+1), color.RGBA{100, 100, 100, 255}, 2)
	return img
}

func display(s string) string {
	if s == "" {
		return "NO INCLUIDO"
	}
	return s
}

var black = color.RGBA{30, 30, 30, 255}

func makePhoto(src image.Image, rng *rand.Rand) *image.RGBA {
	bounds := src.Bounds()
	out := image.NewRGBA(bounds)
	draw.Draw(out, bounds, &image.Uniform{C: color.RGBA{235, 232, 220, 255}}, image.Point{}, draw.Src)
	angle := (rng.Float64()*2 - 1) * math.Pi / 90
	cx, cy := float64(bounds.Dx())/2, float64(bounds.Dy())/2
	sin, cos := math.Sin(angle), math.Cos(angle)
	for y := 0; y < bounds.Dy(); y++ {
		for x := 0; x < bounds.Dx(); x++ {
			dx, dy := float64(x)-cx, float64(y)-cy
			sx := int(cos*dx + sin*dy + cx)
			sy := int(-sin*dx + cos*dy + cy)
			if image.Pt(sx, sy).In(bounds) {
				gray := color.GrayModel.Convert(src.At(sx, sy)).(color.Gray).Y
				n := rng.Intn(13) - 6
				contrast := 0.82
				adjust := func(v uint8) uint8 {
					x := int((float64(v)-128)*contrast+128) + n
					if x < 0 {
						x = 0
					}
					if x > 255 {
						x = 255
					}
					return uint8(x)
				}
				out.SetRGBA(x, y, color.RGBA{adjust(gray), adjust(gray), adjust(gray), 255})
			}
		}
	}
	return out
}

func text(img *image.RGBA, x, y int, s string, c color.RGBA, scale int) {
	for _, r := range strings.ToUpper(s) {
		glyph := font[r]
		for row, bits := range glyph {
			for col := 0; col < 5; col++ {
				if bits&(1<<(4-col)) != 0 {
					draw.Draw(img, image.Rect(x+col*scale, y+row*scale, x+(col+1)*scale, y+(row+1)*scale), &image.Uniform{C: c}, image.Point{}, draw.Src)
				}
			}
		}
		x += 6 * scale
	}
}

var font = map[rune][7]byte{
	' ': {}, 'A': {14, 17, 17, 31, 17, 17, 17}, 'B': {30, 17, 17, 30, 17, 17, 30}, 'C': {14, 17, 16, 16, 16, 17, 14}, 'D': {30, 17, 17, 17, 17, 17, 30}, 'E': {31, 16, 16, 30, 16, 16, 31}, 'F': {31, 16, 16, 30, 16, 16, 16}, 'G': {14, 17, 16, 23, 17, 17, 15}, 'H': {17, 17, 17, 31, 17, 17, 17}, 'I': {14, 4, 4, 4, 4, 4, 14}, 'J': {7, 2, 2, 2, 18, 18, 12}, 'K': {17, 18, 20, 24, 20, 18, 17}, 'L': {16, 16, 16, 16, 16, 16, 31}, 'M': {17, 27, 21, 21, 17, 17, 17}, 'N': {17, 25, 21, 19, 17, 17, 17}, 'O': {14, 17, 17, 17, 17, 17, 14}, 'P': {30, 17, 17, 30, 16, 16, 16}, 'Q': {14, 17, 17, 17, 21, 18, 13}, 'R': {30, 17, 17, 30, 20, 18, 17}, 'S': {15, 16, 16, 14, 1, 1, 30}, 'T': {31, 4, 4, 4, 4, 4, 4}, 'U': {17, 17, 17, 17, 17, 17, 14}, 'V': {17, 17, 17, 17, 17, 10, 4}, 'W': {17, 17, 17, 21, 21, 21, 10}, 'X': {17, 17, 10, 4, 10, 17, 17}, 'Y': {17, 17, 10, 4, 4, 4, 4}, 'Z': {31, 1, 2, 4, 8, 16, 31},
	'0': {14, 17, 19, 21, 25, 17, 14}, '1': {4, 12, 4, 4, 4, 4, 14}, '2': {14, 17, 1, 2, 4, 8, 31}, '3': {30, 1, 1, 14, 1, 1, 30}, '4': {2, 6, 10, 18, 31, 2, 2}, '5': {31, 16, 16, 30, 1, 1, 30}, '6': {14, 16, 16, 30, 17, 17, 14}, '7': {31, 1, 2, 4, 8, 8, 8}, '8': {14, 17, 17, 14, 17, 17, 14}, '9': {14, 17, 17, 15, 1, 1, 14},
	':': {0, 4, 4, 0, 4, 4, 0}, '.': {0, 0, 0, 0, 0, 12, 12}, ',': {0, 0, 0, 0, 4, 4, 8}, '-': {0, 0, 0, 31, 0, 0, 0}, '/': {1, 2, 2, 4, 8, 8, 16}, '$': {4, 15, 20, 14, 5, 30, 4}, '_': {0, 0, 0, 0, 0, 0, 31},
}

func makePDF(jpegBytes []byte, width, height int) []byte {
	var b bytes.Buffer
	objects := [][]byte{
		[]byte("<< /Type /Catalog /Pages 2 0 R >>"), []byte("<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
		[]byte("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /XObject << /Im0 4 0 R >> >> /Contents 5 0 R >>"),
		[]byte(fmt.Sprintf("<< /Type /XObject /Subtype /Image /Width %d /Height %d /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length %d >>\nstream\n%s\nendstream", width, height, len(jpegBytes), jpegBytes)),
		pdfContent(),
	}
	b.WriteString("%PDF-1.4\n")
	offsets := []int{0}
	for i, obj := range objects {
		offsets = append(offsets, b.Len())
		fmt.Fprintf(&b, "%d 0 obj\n", i+1)
		b.Write(obj)
		b.WriteString("\nendobj\n")
	}
	xref := b.Len()
	fmt.Fprintf(&b, "xref\n0 %d\n0000000000 65535 f \n", len(offsets))
	for _, offset := range offsets[1:] {
		fmt.Fprintf(&b, "%010d 00000 n \n", offset)
	}
	fmt.Fprintf(&b, "trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n", len(offsets), xref)
	return b.Bytes()
}

func pdfContent() []byte {
	content := "q\n612 0 0 792 0 0 cm\n/Im0 Do\nQ\n"
	return []byte(fmt.Sprintf("<< /Length %d >>\nstream\n%sendstream", len(content), content))
}
