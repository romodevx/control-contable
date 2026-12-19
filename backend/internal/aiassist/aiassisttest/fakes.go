// Package aiassisttest provides in-memory implementations of aiassist ports.
package aiassisttest

import (
	"context"
	"sync"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
)

// Reader is a configurable in-memory DocumentReader.
type Reader struct {
	Draft domain.RawDraft
	Usage domain.Usage
	Err   error
}

// ReadResponse is one deterministic answer returned by SequenceReader.
type ReadResponse struct {
	Draft domain.RawDraft
	Usage domain.Usage
	Err   error
}

// SequenceReader returns configured provider responses in order and records model names.
type SequenceReader struct {
	mu        sync.Mutex
	Responses []ReadResponse
	Models    []string
}

// Read returns the next response, reusing the final response if exhausted.
func (f *SequenceReader) Read(_ context.Context, _ domain.Document, model string, _ []string) (domain.RawDraft, domain.Usage, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.Models = append(f.Models, model)
	if len(f.Responses) == 0 {
		return domain.RawDraft{}, domain.Usage{}, nil
	}
	index := min(len(f.Models)-1, len(f.Responses)-1)
	response := f.Responses[index]
	return response.Draft, response.Usage, response.Err
}

func (f Reader) Read(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
	return f.Draft, f.Usage, f.Err
}

// Classifier is a configurable in-memory CategoryClassifier.
type Classifier struct {
	Result usecase.Classification
	Usage  domain.Usage
	Err    error
	Calls  []ClassificationCall
	OnCall func(context.Context, string, []string, string) (usecase.Classification, domain.Usage, error)
}

// GroundedClassifier is a configurable, API-free grounded advice provider fake.
type GroundedClassifier struct {
	Result GroundedResponse
	Usage  domain.Usage
	Err    error
	Calls  []GroundedCall
}

// GroundedResponse is one deterministic grounded model response.
type GroundedResponse struct {
	CategoryCode string
	Confidence   float64
	ActivityLink domain.ActivityLink
	PassageIDs   []string
}

// GroundedCall captures untrusted inputs and request-scoped candidates.
type GroundedCall struct {
	Description string
	Activity    string
	Categories  []string
	Passages    []usecase.GroundingPassage
	Model       string
}

// ClassifyGrounded records its inputs and returns the configured response.
func (f *GroundedClassifier) ClassifyGrounded(_ context.Context, description, activity string, categories []string, passages []usecase.GroundingPassage, model string) (usecase.GroundedClassification, domain.Usage, error) {
	f.Calls = append(f.Calls, GroundedCall{Description: description, Activity: activity, Categories: append([]string(nil), categories...), Passages: append([]usecase.GroundingPassage(nil), passages...), Model: model})
	return usecase.GroundedClassification{CategoryCode: f.Result.CategoryCode, Confidence: f.Result.Confidence, ActivityLink: f.Result.ActivityLink, PassageIDs: append([]string(nil), f.Result.PassageIDs...)}, f.Usage, f.Err
}

// ClassificationCall captures provider inputs for use-case assertions.
type ClassificationCall struct {
	Description string
	Codes       []string
	Model       string
}

// Classify returns the configured result and error without provider access.

// Classify records each configured classification call and returns its response.
func (f *Classifier) Classify(ctx context.Context, description string, codes []string, model string) (usecase.Classification, domain.Usage, error) {
	f.Calls = append(f.Calls, ClassificationCall{Description: description, Codes: append([]string(nil), codes...), Model: model})
	if f.OnCall != nil {
		return f.OnCall(ctx, description, codes, model)
	}
	return f.Result, f.Usage, f.Err
}
