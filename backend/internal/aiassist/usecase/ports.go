// Package usecase defines consumer-side ports for AI-assisted capture.
package usecase

import (
	"context"
	"time"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

// QuotaLedger is the consumer-side port to the metadata-only usage ledger.
type QuotaLedger interface {
	LockUser(ctx context.Context, userID string) error
	CountOK(ctx context.Context, userID string, kind domain.Kind, since *time.Time) (int, error)
	Insert(ctx context.Context, row UsageRecord) error
}

// ConsentStore reads and records notice acceptance inside the caller's transaction.
type ConsentStore interface {
	HasAccepted(ctx context.Context, userID string, version domain.ConsentVersion) (bool, error)
	Accept(ctx context.Context, userID string, version domain.ConsentVersion) error
}

// ConsentReader reads the configured consent version inside the caller's transaction.
type ConsentReader interface {
	ConsentState(ctx context.Context, userID string) (version string, accepted bool, err error)
}

// IdempotencyStore atomically claims a hash for 24 hours without storing raw keys or payloads.
type IdempotencyStore interface {
	Claim(ctx context.Context, userID, kind string, keyHash [32]byte, now time.Time) (claimed bool, err error)
}

// UsageRecord is the metadata persisted for one AI operation.
type UsageRecord struct {
	UserID       string
	Kind         domain.Kind
	Usage        domain.Usage
	CostMicroUSD int64
	Outcome      domain.Outcome
	RequestID    string
}

// ProviderResult groups provider output and its metering metadata.
type ProviderResult struct {
	Usage        domain.Usage
	Outcome      domain.Outcome
	CostMicroUSD int64
}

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
