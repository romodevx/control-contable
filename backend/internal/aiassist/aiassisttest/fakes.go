// Package aiassisttest provides in-memory implementations of aiassist ports.
package aiassisttest

import (
	"context"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
)

// Reader is a configurable in-memory DocumentReader.
type Reader struct {
	Draft domain.RawDraft
	Usage domain.Usage
	Err   error
}

func (f Reader) Read(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
	return f.Draft, f.Usage, f.Err
}

// Classifier is a configurable in-memory CategoryClassifier.
type Classifier struct {
	Result usecase.Classification
	Usage  domain.Usage
	Err    error
}

// Classify returns the configured result and error without provider access.
func (f Classifier) Classify(context.Context, string, []string, string) (usecase.Classification, domain.Usage, error) {
	return f.Result, f.Usage, f.Err
}
