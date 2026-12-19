package cfdixml

import (
	"bytes"
	"errors"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

// Parser adapts the CFDI XML parser to the extraction use case port.
type Parser struct{}

// Parse maps parser sentinels to fixed domain errors without exposing input data.
func (Parser) Parse(data []byte) (domain.RawDraft, error) {
	draft, err := Parse(bytes.NewReader(data))
	switch {
	case errors.Is(err, ErrNotCFDI):
		return domain.RawDraft{}, domain.ErrUnsupportedFile
	case errors.Is(err, ErrTooLarge):
		return domain.RawDraft{}, domain.ErrPayloadTooLarge
	default:
		return draft, err
	}
}
