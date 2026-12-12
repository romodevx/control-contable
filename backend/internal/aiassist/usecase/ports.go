// Package usecase defines consumer-side ports for AI-assisted capture.
package usecase

import (
	"context"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

// DocumentReader extracts a proposed draft from a supported document.
type DocumentReader interface {
	Read(ctx context.Context, document domain.Document, model string, catalogCodes []string) (domain.RawDraft, domain.Usage, error)
}

// Classification is the model's untrusted category suggestion.
type Classification struct {
	CategoryCode string  `json:"category_code"`
	Explanation  string  `json:"explanation"`
	Confidence   float64 `json:"confidence"`
}

// CategoryClassifier maps a description to one catalog key.
type CategoryClassifier interface {
	Classify(ctx context.Context, description string, catalogCodes []string, model string) (Classification, domain.Usage, error)
}
