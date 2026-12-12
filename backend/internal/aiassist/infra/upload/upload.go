// Package upload validates untrusted upload bytes and normalizes images in memory.
package upload

import (
	"bytes"
	"compress/zlib"
	"context"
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
	maxDecodedBytes  = 128 << 20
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
	pages, _, err := PDFPageCountContext(context.Background(), data)
	return pages, err
}

// PDFPageCountContext counts pages and reports the bounded parser's work units.
// The scanner returns ErrUnsupported for an unterminated token.
func PDFPageCountContext(ctx context.Context, data []byte) (int, int64, error) {
	if err := ctx.Err(); err != nil {
		return 0, 0, err
	}
	starts, err := streamRanges(ctx, data)
	if err != nil {
		return 0, 0, err
	}
	work := int64(len(data)) // stream marker scan
	visible := append([]byte(nil), data...)
	for _, start := range starts {
		if err := ctx.Err(); err != nil {
			return 0, 0, err
		}
		clear(visible[start.start:start.end])
	}
	work += int64(len(data)) // copy
	work += int64(len(data)) // page pattern scan
	count := len(pagePattern.FindAll(visible, -1))
	pageTreeCount, _, scanErr := maxPagesDictionaryCountContext(ctx, visible)
	work += int64(len(data)) // dictionary scanner
	if scanErr != nil {
		return 0, work, scanErr
	}
	inflated := 0
	for _, start := range starts {
		if err := ctx.Err(); err != nil {
			return 0, work, err
		}
		compressed := data[start.start:start.end]
		reader, err := zlib.NewReader(bytes.NewReader(compressed))
		if err != nil {
			continue
		}
		work += int64(len(compressed)) // compressed input supplied to zlib
		remaining := maxInflatedBytes - inflated
		decoded, readErr := io.ReadAll(io.LimitReader(contextReader{ctx: ctx, reader: reader}, int64(remaining)+1))
		closeErr := reader.Close()
		if err := ctx.Err(); err != nil {
			return 0, work, err
		}
		if len(decoded) > remaining {
			return 0, work, ErrUnsupported
		}
		if readErr != nil || closeErr != nil {
			continue
		}
		inflated += len(decoded)
		work += int64(len(decoded)) // inflated bytes produced by zlib
		work += int64(len(decoded)) // page pattern scan
		count += len(pagePattern.FindAll(decoded, -1))
		inflatedPageTreeCount, _, scanErr := maxPagesDictionaryCountContext(ctx, decoded)
		work += int64(len(decoded)) // dictionary scan
		if scanErr != nil {
			return 0, work, scanErr
		}
		pageTreeCount = max(pageTreeCount, inflatedPageTreeCount)
	}
	if work > 5*int64(len(data)+inflated) {
		return 0, work, ErrUnsupported
	}
	count = max(count, pageTreeCount)
	if count == 0 {
		return 0, work, ErrUnsupported
	}
	return count, work, nil
}

type contextReader struct {
	ctx    context.Context
	reader io.Reader
}

func (r contextReader) Read(buffer []byte) (int, error) {
	if err := r.ctx.Err(); err != nil {
		return 0, err
	}
	return r.reader.Read(buffer)
}

type pdfStreamRange struct{ start, end int }

func streamRanges(ctx context.Context, data []byte) ([]pdfStreamRange, error) {
	streams := make([]pdfStreamRange, 0)
	position := 0
	for position < len(data) {
		if position&4095 == 0 {
			if err := ctx.Err(); err != nil {
				return nil, err
			}
		}
		relative := bytes.Index(data[position:], []byte("stream"))
		if relative < 0 {
			break
		}
		marker := position + relative
		content := marker + len("stream")
		if content < len(data) && data[content] == '\r' {
			content++
		}
		if content >= len(data) || data[content] != '\n' {
			position = marker + len("stream")
			continue
		}
		content++
		endRelative := bytes.Index(data[content:], []byte("endstream"))
		if endRelative < 0 {
			break
		}
		end := content + endRelative
		streams = append(streams, pdfStreamRange{start: content, end: end})
		position = end + len("endstream")
	}
	return streams, nil
}

func maxPagesDictionaryCountContext(ctx context.Context, data []byte) (int, int64, error) {
	maxCount := 0
	var examined int64
	for start := 0; start+1 < len(data); start++ {
		if start&4095 == 0 {
			if err := ctx.Err(); err != nil {
				return maxCount, examined, err
			}
		}
		if data[start] != '<' || data[start+1] != '<' {
			continue
		}
		end, scanned := dictionaryEndCount(data, start)
		examined += int64(scanned)
		if end < 0 {
			break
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
	return maxCount, examined, nil
}

func dictionaryEnd(data []byte, start int) int {
	end, _ := dictionaryEndCount(data, start)
	return end
}

func dictionaryEndCount(data []byte, start int) (int, int) {
	depth := 0
	for index := start; index < len(data); index++ {
		switch data[index] {
		case '(':
			index = literalStringEnd(data, index)
			if index < 0 {
				return -1, len(data) - start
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
				return -1, len(data) - start
			}
			continue
		case '>':
			if index+1 >= len(data) || data[index+1] != '>' {
				continue
			}
			depth--
			index++
			if depth == 0 {
				return index + 1, index + 1 - start
			}
		}
	}
	return -1, len(data) - start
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
	return PrepareImageContext(context.Background(), nil, kind, data)
}

// PrepareImageContext validates image dimensions before decoding and bounds
// concurrent image decodes process-wide when a semaphore is supplied.
func PrepareImageContext(ctx context.Context, decodes *DecodeSemaphore, kind domain.DocumentKind, data []byte) (domain.Document, error) {
	if kind != domain.DocumentJPEG && kind != domain.DocumentPNG {
		return domain.Document{}, ErrUnsupported
	}
	if err := ctx.Err(); err != nil {
		return domain.Document{}, err
	}
	config, _, err := image.DecodeConfig(bytes.NewReader(data))
	if err != nil {
		return domain.Document{}, ErrUnsupported
	}
	if config.Width <= 0 || config.Height <= 0 || config.Width > maxImageSide || config.Height > maxImageSide ||
		int64(config.Width)*int64(config.Height) > maxImagePixels || estimateDecodedBytes(config, is16BitPNG(data)) > decodedBudgetFor(kind, data) {
		return domain.Document{}, ErrUnsupported
	}
	release := func() {}
	if decodes != nil {
		release, err = decodes.Acquire(ctx)
		if err != nil {
			return domain.Document{}, err
		}
	}
	defer release()
	if err := ctx.Err(); err != nil {
		return domain.Document{}, err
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

func estimateDecodedBytes(config image.Config, highBitDepth bool) int64 {
	bytesPerPixel := int64(4)
	if highBitDepth {
		bytesPerPixel = 8
	}
	return int64(config.Width) * int64(config.Height) * bytesPerPixel
}

func is16BitPNG(data []byte) bool {
	return len(data) >= 26 && bytes.HasPrefix(data, []byte("\x89PNG\r\n\x1a\n")) && data[24] == 16
}

func decodedBudgetFor(kind domain.DocumentKind, data []byte) int64 {
	budget := int64(maxDecodedBytes)
	if kind == domain.DocumentJPEG && isProgressiveJPEG(data) {
		budget /= 2
	}
	return budget
}

func isProgressiveJPEG(data []byte) bool {
	for index := 2; index+3 < len(data); {
		if data[index] != 0xff {
			index++
			continue
		}
		for index < len(data) && data[index] == 0xff {
			index++
		}
		if index >= len(data) {
			return false
		}
		marker := data[index]
		index++
		if marker == 0xd9 || marker == 0xda {
			return false
		}
		if marker >= 0xd0 && marker <= 0xd7 || marker == 0x01 {
			continue
		}
		if index+1 >= len(data) {
			return false
		}
		length := int(data[index])<<8 | int(data[index+1])
		if length < 2 || index+length > len(data) {
			return false
		}
		if marker == 0xc2 {
			return true
		}
		index += length
	}
	return false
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
