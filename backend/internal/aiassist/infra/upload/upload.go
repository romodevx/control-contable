// Package upload validates untrusted upload bytes and normalizes images in memory.
package upload

import (
	"bytes"
	"compress/zlib"
	"errors"
	"image"
	"image/color"
	"image/jpeg"
	"io"
	"regexp"
	"strconv"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

const (
	// MaxUploadBytes caps non-XML uploads before multipart parsing.
	MaxUploadBytes   = 5 << 20
	maxXMLBytes      = 1 << 20
	maxInflatedBytes = 20 << 20
	maxImagePixels   = 40_000_000
	maxImageSide     = 12000
	maxImageEdge     = 1568
	maxPDFPages      = 10000
)

var (
	// ErrUnsupported indicates an unrecognized or invalid document.
	ErrUnsupported = errors.New("aiassist: unsupported document")
	// ErrTooLarge indicates a document exceeded its per-kind size limit.
	ErrTooLarge = errors.New("aiassist: upload too large")
	// ErrTooManyPages indicates a PDF contains more than three pages.
	ErrTooManyPages  = errors.New("aiassist: too many PDF pages")
	separatorPattern = `(?:[\x00\t\n\f\r ]|%[^\r\n]*(?:\r\n|\r|\n|$))*`
	pagePattern      = regexp.MustCompile(`/Type` + separatorPattern + `/Page\b`)
	pagesTypePattern = regexp.MustCompile(`/Type` + separatorPattern + `/Pages\b`)
	countPattern     = regexp.MustCompile(`/Count` + separatorPattern + `([0-9]+)\b`)
	streamPattern    = regexp.MustCompile(`stream\r?\n`)
)

// Sniff determines a document kind from its bytes, ignoring client metadata.
func Sniff(data []byte) (domain.DocumentKind, error) {
	switch {
	case bytes.HasPrefix(data, []byte{0xff, 0xd8, 0xff}):
		return domain.DocumentJPEG, nil
	case bytes.HasPrefix(data, []byte("\x89PNG\r\n\x1a\n")):
		return domain.DocumentPNG, nil
	case bytes.HasPrefix(data, []byte("%PDF-")):
		return domain.DocumentPDF, nil
	}
	text := data
	if bytes.HasPrefix(text, []byte{0xef, 0xbb, 0xbf}) {
		text = text[3:]
	}
	text = bytes.TrimLeft(text, " \t\r\n\v\f")
	if bytes.HasPrefix(text, []byte("<?xml")) || hasXMLRootStart(text) {
		return domain.DocumentXML, nil
	}
	return "", ErrUnsupported
}

// hasXMLRootStart only sniffs that the bytes look like XML: an XML declaration or an
// ASCII-letter root (narrower than XML NameStartChar on purpose). It does not check
// the root element; the CFDI parser (infra/cfdixml) later rejects anything that is not
// a well-formed cfdi:Comprobante 4.0.
func hasXMLRootStart(data []byte) bool {
	return len(data) >= 2 && data[0] == '<' && ((data[1] >= 'A' && data[1] <= 'Z') || (data[1] >= 'a' && data[1] <= 'z'))
}

// CheckSize enforces the per-kind maximum upload size.
func CheckSize(kind domain.DocumentKind, n int) error {
	limit := MaxUploadBytes
	if kind == domain.DocumentXML {
		limit = maxXMLBytes
	}
	if kind != domain.DocumentJPEG && kind != domain.DocumentPNG && kind != domain.DocumentPDF && kind != domain.DocumentXML {
		return ErrUnsupported
	}
	if n < 0 || n > limit {
		return ErrTooLarge
	}
	return nil
}

// PDFPageCount counts page dictionaries in raw PDF bytes and Flate streams.
func PDFPageCount(data []byte) (int, error) {
	starts := streamPattern.FindAllIndex(data, -1)
	visible := append([]byte(nil), data...)
	for _, start := range starts {
		endRel := bytes.Index(data[start[1]:], []byte("endstream"))
		if endRel >= 0 {
			for i := start[1]; i < start[1]+endRel; i++ {
				visible[i] = ' '
			}
		}
	}
	count := len(pagePattern.FindAll(visible, -1))
	pageTreeCount := maxPagesDictionaryCount(visible)
	inflated := 0
	for _, start := range starts {
		endRel := bytes.Index(data[start[1]:], []byte("endstream"))
		if endRel < 0 {
			continue
		}
		compressed := data[start[1] : start[1]+endRel]
		reader, err := zlib.NewReader(bytes.NewReader(compressed))
		if err != nil {
			continue
		}
		remaining := maxInflatedBytes - inflated
		decoded, readErr := io.ReadAll(io.LimitReader(reader, int64(remaining)+1))
		closeErr := reader.Close()
		if len(decoded) > remaining {
			return 0, ErrUnsupported
		}
		if readErr != nil || closeErr != nil {
			continue
		}
		inflated += len(decoded)
		count += len(pagePattern.FindAll(decoded, -1))
		pageTreeCount = max(pageTreeCount, maxPagesDictionaryCount(decoded))
	}
	count = max(count, pageTreeCount)
	if count == 0 {
		return 0, ErrUnsupported
	}
	return count, nil
}

func maxPagesDictionaryCount(data []byte) int {
	maxCount := 0
	for start := 0; start+1 < len(data); start++ {
		if data[start] != '<' || data[start+1] != '<' {
			continue
		}
		end := dictionaryEnd(data, start)
		if end < 0 {
			continue
		}
		dictionary := data[start:end]
		if !pagesTypePattern.Match(dictionary) {
			start = end - 1
			continue
		}
		for _, match := range countPattern.FindAllSubmatch(dictionary, -1) {
			parsed, err := strconv.ParseUint(string(match[1]), 10, 64)
			if err != nil || parsed > maxPDFPages {
				maxCount = maxPDFPages + 1
				continue
			}
			maxCount = max(maxCount, int(parsed))
		}
		start = end - 1
	}
	return maxCount
}

func dictionaryEnd(data []byte, start int) int {
	depth := 0
	for index := start; index < len(data); index++ {
		switch data[index] {
		case '(':
			index = literalStringEnd(data, index)
			if index < 0 {
				return -1
			}
			continue
		case '%':
			index = commentEnd(data, index)
			continue
		case '<':
			if index+1 < len(data) && data[index+1] == '<' {
				depth++
				index++
				continue
			}
			index = hexStringEnd(data, index)
			if index < 0 {
				return -1
			}
			continue
		case '>':
			if index+1 >= len(data) || data[index+1] != '>' {
				continue
			}
			depth--
			index++
			if depth == 0 {
				return index + 1
			}
		}
	}
	return -1
}

func literalStringEnd(data []byte, start int) int {
	depth := 1
	for index := start + 1; index < len(data); index++ {
		switch data[index] {
		case '\\':
			index++
		case '(':
			depth++
		case ')':
			depth--
			if depth == 0 {
				return index
			}
		}
	}
	return -1
}

func hexStringEnd(data []byte, start int) int {
	for index := start + 1; index < len(data); index++ {
		if data[index] == '>' {
			return index
		}
	}
	return -1
}

func commentEnd(data []byte, start int) int {
	for index := start + 1; index < len(data); index++ {
		if data[index] == '\r' || data[index] == '\n' {
			return index
		}
	}
	return len(data)
}

// CheckPDF rejects invalid PDFs and PDFs with more than three pages.
func CheckPDF(data []byte) error {
	pages, err := PDFPageCount(data)
	if err != nil {
		return err
	}
	if pages > 3 {
		return ErrTooManyPages
	}
	return nil
}

// PrepareImage validates, resizes, composites, and JPEG-encodes an image.
func PrepareImage(kind domain.DocumentKind, data []byte) (domain.Document, error) {
	if kind != domain.DocumentJPEG && kind != domain.DocumentPNG {
		return domain.Document{}, ErrUnsupported
	}
	config, _, err := image.DecodeConfig(bytes.NewReader(data))
	if err != nil {
		return domain.Document{}, ErrUnsupported
	}
	if config.Width <= 0 || config.Height <= 0 || config.Width > maxImageSide || config.Height > maxImageSide || int64(config.Width)*int64(config.Height) > maxImagePixels {
		return domain.Document{}, ErrUnsupported
	}
	img, _, err := image.Decode(bytes.NewReader(data))
	if err != nil {
		return domain.Document{}, ErrUnsupported
	}
	bounds := img.Bounds()
	width, height := bounds.Dx(), bounds.Dy()
	if width > maxImageEdge || height > maxImageEdge {
		if width >= height {
			height = height * maxImageEdge / width
			width = maxImageEdge
		} else {
			width = width * maxImageEdge / height
			height = maxImageEdge
		}
	}
	if width < 1 {
		width = 1
	}
	if height < 1 {
		height = 1
	}
	resized := boxResize(img, width, height)
	var out bytes.Buffer
	if err := jpeg.Encode(&out, resized, &jpeg.Options{Quality: 85}); err != nil {
		return domain.Document{}, ErrUnsupported
	}
	return domain.Document{Kind: domain.DocumentJPEG, Bytes: out.Bytes()}, nil
}

// boxResize uses integer overlap weights for an area average: O(srcW*srcH) time
// and O(dstW*dstH) memory.
func boxResize(src image.Image, dstW, dstH int) *image.RGBA {
	b := src.Bounds()
	dst := image.NewRGBA(image.Rect(0, 0, dstW, dstH))
	for dy := 0; dy < dstH; dy++ {
		for dx := 0; dx < dstW; dx++ {
			x0, x1 := dx*b.Dx()/dstW, (dx+1)*b.Dx()/dstW
			y0, y1 := dy*b.Dy()/dstH, (dy+1)*b.Dy()/dstH
			if x1 <= x0 {
				x1 = x0 + 1
			}
			if y1 <= y0 {
				y1 = y0 + 1
			}
			var rr, gg, bb, aa uint64
			samples := uint64(0)
			for sy := y0; sy < y1; sy++ {
				for sx := x0; sx < x1; sx++ {
					r, g, bl, a := src.At(b.Min.X+sx, b.Min.Y+sy).RGBA()
					rr += uint64(r)
					gg += uint64(g)
					bb += uint64(bl)
					aa += uint64(a)
					samples++
				}
			}
			if samples == 0 {
				samples = 1
			}
			alpha := aa / samples
			red := rr / samples
			green := gg / samples
			blue := bb / samples
			// Composite premultiplied source colors over opaque white.
			inv := uint64(0xffff) - alpha
			red += inv
			green += inv
			blue += inv
			// Each premultiplied channel plus its white contribution is <= 65535.
			dst.SetRGBA(dx, dy, color.RGBA{R: uint8(red >> 8), G: uint8(green >> 8), B: uint8(blue >> 8), A: 255}) //nolint:gosec
		}
	}
	return dst
}
