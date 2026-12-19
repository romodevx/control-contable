// Package fakeai contains a deterministic provider for local development and load tests.
package fakeai

import (
	"context"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
)

// Provider returns safe, deterministic placeholders and never performs network calls.
type Provider struct{}

// New returns the deterministic local provider.
func New() Provider { return Provider{} }

func (Provider) Read(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
	return domain.RawDraft{}, domain.Usage{}, nil
}

// Classify selects the first allowed category at deliberately low confidence.
func (Provider) Classify(_ context.Context, _ string, codes []string, model string) (usecase.Classification, domain.Usage, error) {
	return usecase.Classification{CategoryCode: first(codes), Confidence: 0.1}, usage(model), nil
}

// SuggestActivities returns the first allowed activity with a synthetic label.
func (Provider) SuggestActivities(_ context.Context, _ string, codes []string, model string) ([]usecase.ActivityClassification, domain.Usage, error) {
	if len(codes) == 0 {
		return []usecase.ActivityClassification{}, usage(model), nil
	}
	return []usecase.ActivityClassification{{Code: codes[0], Label: "Actividad de prueba", Confidence: 0.1}}, usage(model), nil
}

// ClassifyGrounded returns an ungrounded placeholder and intentionally selects no citations.
func (Provider) ClassifyGrounded(_ context.Context, _, _ string, codes []string, _ []usecase.GroundingPassage, model string) (usecase.GroundedClassification, domain.Usage, error) {
	return usecase.GroundedClassification{CategoryCode: first(codes), Confidence: 0.1}, usage(model), nil
}

func first(values []string) string {
	if len(values) == 0 {
		return ""
	}
	return values[0]
}

func usage(model string) domain.Usage { return domain.Usage{Model: model} }

var (
	_ usecase.DocumentReader     = Provider{}
	_ usecase.CategoryClassifier = Provider{}
	_ usecase.ActivityClassifier = Provider{}
	_ usecase.GroundedClassifier = Provider{}
)
