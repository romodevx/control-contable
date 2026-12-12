package upload

import (
	"errors"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

// Inspector adapts upload safety checks to the extraction use case's consumer port.
type Inspector struct{}

// Sniff identifies a document by its bytes and returns client-safe domain errors.
func (Inspector) Sniff(data []byte) (domain.DocumentKind, error) {
	kind, err := Sniff(data)
	if errors.Is(err, ErrUnsupported) {
		return "", domain.ErrUnsupportedFile
	}
	return kind, err
}

// Check enforces byte and PDF page limits.
func (Inspector) Check(kind domain.DocumentKind, data []byte) error {
	if err := CheckSize(kind, len(data)); err != nil {
		return mapUploadError(err)
	}
	if kind == domain.DocumentPDF {
		return mapUploadError(CheckPDF(data))
	}
	return nil
}

// Prepare returns sanitized JPEG bytes, or preserves checked PDF/XML bytes.
func (Inspector) Prepare(kind domain.DocumentKind, data []byte) (domain.Document, error) {
	switch kind {
	case domain.DocumentJPEG, domain.DocumentPNG:
		doc, err := PrepareImage(kind, data)
		return doc, mapUploadError(err)
	case domain.DocumentPDF, domain.DocumentXML:
		return domain.Document{Kind: kind, Bytes: append([]byte(nil), data...)}, nil
	default:
		return domain.Document{}, domain.ErrUnsupportedFile
	}
}

func mapUploadError(err error) error {
	switch {
	case err == nil:
		return nil
	case errors.Is(err, ErrTooLarge), errors.Is(err, ErrTooManyPages):
		return domain.ErrPayloadTooLarge
	case errors.Is(err, ErrUnsupported):
		return domain.ErrUnsupportedFile
	default:
		return err
	}
}
