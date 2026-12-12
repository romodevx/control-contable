package upload

import (
	"bytes"
	"compress/zlib"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

func TestSniff(t *testing.T) {
	for _, tc := range []struct {
		name    string
		data    []byte
		want    domain.DocumentKind
		wantErr error
	}{
		{"jpeg", []byte{0xff, 0xd8, 0xff}, domain.DocumentJPEG, nil},
		{"png", []byte("\x89PNG\r\n\x1a\n"), domain.DocumentPNG, nil},
		{"pdf", []byte("%PDF-1.7"), domain.DocumentPDF, nil},
		{"xml", []byte("\xef\xbb\xbf \t\n<?xml version='1.0'?>"), domain.DocumentXML, nil},
		{"xml root", []byte(" \n<root/>"), domain.DocumentXML, nil},
		{"xml unclosed root", []byte("<texto sin cerrar"), domain.DocumentXML, nil},
		{"xml less than space", []byte("< "), "", ErrUnsupported},
		{"xml less than digit", []byte("<1root"), "", ErrUnsupported},
		{"unsupported", []byte("hello"), "", ErrUnsupported},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, err := Sniff(tc.data)
			require.ErrorIs(t, err, tc.wantErr)
			require.Equal(t, tc.want, got)
		})
	}
}

func TestInspectorMapsUploadSentinelsAndPreservesPDF(t *testing.T) {
	inspector := Inspector{}
	_, err := inspector.Sniff([]byte("unknown"))
	require.ErrorIs(t, err, domain.ErrUnsupportedFile)
	require.ErrorIs(t, inspector.Check(domain.DocumentPDF, []byte("%PDF-1.7\n/Type /Pages\n"+repeatPage(4))), domain.ErrPayloadTooLarge)
	pdf := []byte("%PDF-1.7\n/Type /Pages\n" + repeatPage(1))
	document, err := inspector.Prepare(domain.DocumentPDF, pdf)
	require.NoError(t, err)
	require.Equal(t, domain.DocumentPDF, document.Kind)
	require.Equal(t, pdf, document.Bytes)
}

func TestCheckSize(t *testing.T) {
	for _, tc := range []struct {
		kind  domain.DocumentKind
		limit int
	}{{domain.DocumentJPEG, MaxUploadBytes}, {domain.DocumentPNG, MaxUploadBytes}, {domain.DocumentPDF, MaxUploadBytes}, {domain.DocumentXML, 1 << 20}} {
		require.NoError(t, CheckSize(tc.kind, tc.limit))
		require.ErrorIs(t, CheckSize(tc.kind, tc.limit+1), ErrTooLarge)
	}
	require.ErrorIs(t, CheckSize("other", 1), ErrUnsupported)
	require.ErrorIs(t, CheckSize(domain.DocumentXML, -1), ErrTooLarge)
}

func TestPDFPageCountAndCheck(t *testing.T) {
	for _, n := range []int{1, 3, 4} {
		data := []byte("%PDF-1.7\n/Type /Pages\n" + repeatPage(n))
		got, err := PDFPageCount(data)
		require.NoError(t, err)
		require.Equal(t, n, got)
		if n > 3 {
			require.ErrorIs(t, CheckPDF(data), ErrTooManyPages)
		} else {
			require.NoError(t, CheckPDF(data))
		}
	}
	compressed := zlibData(t, []byte("/Type /Page /Type /Page"))
	pdf := append([]byte("%PDF\nstream\n"), compressed...)
	pdf = append(pdf, []byte("\nendstream")...)
	got, err := PDFPageCount(pdf)
	require.NoError(t, err)
	require.Equal(t, 2, got)
	_, err = PDFPageCount([]byte("%PDF\n/Type /Pages"))
	require.ErrorIs(t, err, ErrUnsupported)
	require.ErrorIs(t, CheckPDF([]byte("%PDF\n/Type /Pages")), ErrUnsupported)
	_, err = PDFPageCount(append([]byte("%PDF\nstream\n"), bytes.Repeat([]byte("x"), maxInflatedBytes+1)...))
	require.ErrorIs(t, err, ErrUnsupported)
	_, err = PDFPageCount([]byte("%PDF\nstream\nnot-zlib\nendstream"))
	require.ErrorIs(t, err, ErrUnsupported)
}

func TestPDFPageCountToleratesSeparatorsAndComments(t *testing.T) {
	data := []byte("%PDF-1.7\n/Type\t% comment\r\n\f/Page\x00 /Type\r\n/Pages")
	got, err := PDFPageCount(data)
	require.NoError(t, err)
	require.Equal(t, 1, got)
}

func TestCheckPDFUsesPagesDictionaryCount(t *testing.T) {
	data := []byte("%PDF-1.7\n<< /Type\t% comment\n/Pages /Count 5 >>\n" + repeatPage(2))
	require.ErrorIs(t, CheckPDF(data), ErrTooManyPages)
}

func TestCheckPDFIgnoresDictionaryDelimitersInStringsCommentsAndHexStrings(t *testing.T) {
	for _, content := range []string{
		"(>> fake) /Count 5",
		"(nested (>> fake) and escaped \\( text \\) text) /Count 5",
		"% >> fake\n/Count 5",
		"% >> fake\r/Count 5",
		"<abc << >> fake> /Count 5",
	} {
		t.Run(content, func(t *testing.T) {
			data := []byte("%PDF-1.7\n<< /Type /Pages " + content + " >>\n" + repeatPage(2))
			require.ErrorIs(t, CheckPDF(data), ErrTooManyPages)
		})
	}
}

func TestPDFDictionaryScannerHandlesUnterminatedTokens(t *testing.T) {
	require.Equal(t, -1, dictionaryEnd([]byte("<< (unterminated"), 0))
	require.Equal(t, -1, dictionaryEnd([]byte("<< <unterminated"), 0))
	require.Equal(t, -1, dictionaryEnd([]byte("<< % comment >>"), 0))
	require.Equal(t, len("% comment"), commentEnd([]byte("% comment"), 0))
}

func TestPDFPageCountIgnoresCountOutsidePagesDictionary(t *testing.T) {
	data := []byte("%PDF-1.7\n<< /Type /Catalog /Count 99 >>\n" + repeatPage(1))
	got, err := PDFPageCount(data)
	require.NoError(t, err)
	require.Equal(t, 1, got)
}

func TestCheckPDFRejectsHugePagesDictionaryCount(t *testing.T) {
	data := []byte("%PDF-1.7\n<< /Type /Pages /Count 999999999999999999999999 >>\n" + repeatPage(1))
	require.ErrorIs(t, CheckPDF(data), ErrTooManyPages)
}

func TestPDFPageCountReadsInflatedPagesDictionaryCount(t *testing.T) {
	compressed := zlibData(t, []byte("<< /Type /Pages /Count 5 >>"))
	pdf := append([]byte("%PDF\nstream\n"), compressed...)
	pdf = append(pdf, []byte("\nendstream")...)
	require.ErrorIs(t, CheckPDF(pdf), ErrTooManyPages)
}

func TestPrepareImage(t *testing.T) {
	large := image.NewRGBA(image.Rect(0, 0, 3000, 1000))
	large.Set(0, 0, color.RGBA{R: 255, A: 255})
	var src bytes.Buffer
	require.NoError(t, jpeg.Encode(&src, large, nil))
	doc, err := PrepareImage(domain.DocumentJPEG, src.Bytes())
	require.NoError(t, err)
	require.Equal(t, domain.DocumentJPEG, doc.Kind)
	decoded, _, err := image.Decode(bytes.NewReader(doc.Bytes))
	require.NoError(t, err)
	require.Equal(t, 1568, decoded.Bounds().Dx())
	require.InDelta(t, 523, decoded.Bounds().Dy(), 1)
	small := image.NewRGBA(image.Rect(0, 0, 8, 5))
	small.Set(0, 0, color.RGBA{R: 255, A: 255})
	src.Reset()
	require.NoError(t, png.Encode(&src, small))
	doc, err = PrepareImage(domain.DocumentPNG, src.Bytes())
	require.NoError(t, err)
	decoded, _, err = image.Decode(bytes.NewReader(doc.Bytes))
	require.NoError(t, err)
	require.Equal(t, image.Rect(0, 0, 8, 5), decoded.Bounds())
	transparent := image.NewRGBA(image.Rect(0, 0, 2, 2))
	src.Reset()
	require.NoError(t, png.Encode(&src, transparent))
	doc, err = PrepareImage(domain.DocumentPNG, src.Bytes())
	require.NoError(t, err)
	decoded, _, err = image.Decode(bytes.NewReader(doc.Bytes))
	require.NoError(t, err)
	r, g, b, _ := decoded.At(0, 0).RGBA()
	require.Greater(t, r, uint32(60000))
	require.Greater(t, g, uint32(60000))
	require.Greater(t, b, uint32(60000))
	var jpegBytes bytes.Buffer
	require.NoError(t, jpeg.Encode(&jpegBytes, small, nil))
	plain := jpegBytes.Bytes()
	exif := []byte{0xff, 0xe1, 0, 12, 'E', 'x', 'i', 'f', 0, 0, 1, 2, 3, 4}
	withExif := append(append(append([]byte{}, plain[:2]...), exif...), plain[2:]...)
	doc, err = PrepareImage(domain.DocumentJPEG, withExif)
	require.NoError(t, err)
	require.NotContains(t, string(doc.Bytes), "Exif")
}

func TestPrepareImageRejectsPixelBombFromConfig(t *testing.T) {
	data := []byte{137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 'I', 'H', 'D', 'R', 0, 0, 78, 32, 0, 0, 78, 32, 8, 2, 0, 0, 0}
	_, err := PrepareImage(domain.DocumentPNG, data)
	require.ErrorIs(t, err, ErrUnsupported)
}

func TestPrepareImageRejectsInvalidInput(t *testing.T) {
	_, err := PrepareImage(domain.DocumentPDF, []byte("not image"))
	require.ErrorIs(t, err, ErrUnsupported)
	_, err = PrepareImage(domain.DocumentJPEG, []byte("not image"))
	require.ErrorIs(t, err, ErrUnsupported)
	_, err = PrepareImage(domain.DocumentPNG, []byte("\x89PNG\r\n\x1a\n"))
	require.ErrorIs(t, err, ErrUnsupported)
	var encoded bytes.Buffer
	require.NoError(t, png.Encode(&encoded, image.NewRGBA(image.Rect(0, 0, 2, 2))))
	_, err = PrepareImage(domain.DocumentPNG, encoded.Bytes()[:33])
	require.ErrorIs(t, err, ErrUnsupported)
}

func repeatPage(n int) string {
	out := ""
	for i := 0; i < n; i++ {
		out += "obj /Type /Page endobj\n"
	}
	return out
}
func zlibData(t *testing.T, data []byte) []byte {
	t.Helper()
	var b bytes.Buffer
	w := zlib.NewWriter(&b)
	_, err := w.Write(data)
	require.NoError(t, err)
	require.NoError(t, w.Close())
	return b.Bytes()
}
