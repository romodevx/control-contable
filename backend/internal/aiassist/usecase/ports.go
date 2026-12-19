// Package usecase defines consumer-side ports for AI-assisted capture.
package usecase

import (
	"context"
	"time"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/kernel/fiscal"
)

// QuotaLedger is the consumer-side port to the metadata-only usage ledger.
type QuotaLedger interface {
	LockUser(ctx context.Context, userID string) error
	CountOK(ctx context.Context, userID string, kind domain.Kind, since *time.Time) (int, error)
	CountBilledSince(ctx context.Context, userID string, since time.Time) (int, error)
	CostSince(ctx context.Context, userID string, since time.Time) (int64, error)
	GlobalCostOn(ctx context.Context, day time.Time) (int64, error)
	Insert(ctx context.Context, row UsageRecord) error
}

// ConsentStore reads and records notice acceptance inside the caller's transaction.
type ConsentStore interface {
	HasAccepted(ctx context.Context, userID string, version domain.ConsentVersion) (bool, error)
	Accept(ctx context.Context, userID string, version domain.ConsentVersion) error
	Withdraw(ctx context.Context, userID string, at time.Time) error
}

// ConsentReader reads the configured consent version inside the caller's transaction.
type ConsentReader interface {
	ConsentState(ctx context.Context, userID string) (version string, accepted bool, err error)
}

// IdempotencyStore atomically claims a hash for 24 hours without storing raw keys or payloads.
type IdempotencyStore interface {
	Claim(ctx context.Context, userID, kind string, keyHash [32]byte, now time.Time) (claimed bool, err error)
	Release(ctx context.Context, userID, kind string, keyHash [32]byte) error
}

// UsageRecord is the metadata persisted for one AI operation.
type UsageRecord struct {
	UserID        string
	Kind          domain.Kind
	PromptVersion string
	CorpusVersion string
	Usage         domain.Usage
	CostMicroUSD  int64
	Outcome       domain.Outcome
	RequestID     string
}

// ProviderResult groups provider output and its metering metadata.
type ProviderResult struct {
	Usage        domain.Usage
	Outcome      domain.Outcome
	CostMicroUSD int64
	Calls        []CallRecord
	SkipRecord   bool
}

// CallRecord contains metering data for one actual provider call.
type CallRecord struct {
	Usage         domain.Usage
	PromptVersion string
	CorpusVersion string
	Outcome       domain.Outcome
	CostMicroUSD  int64
}

// DocumentReader extracts a proposed draft from a supported document.
type DocumentReader interface {
	Read(ctx context.Context, document domain.Document, model string, catalogCodes []string) (domain.RawDraft, domain.Usage, error)
}

// DocumentInspector validates media bytes without exposing upload infrastructure.
type DocumentInspector interface {
	Sniff(context.Context, []byte) (domain.DocumentKind, error)
	Check(context.Context, domain.DocumentKind, []byte) error
	Prepare(context.Context, domain.DocumentKind, []byte) (domain.Document, error)
}

// XMLParser deterministically parses CFDI XML into raw extraction fields.
type XMLParser interface {
	Parse([]byte) (domain.RawDraft, error)
}

// CategoryCatalog returns accepted expense category codes.
type CategoryCatalog interface {
	Codes(ctx context.Context, userID string) ([]string, error)
}

// RFCOwnership checks a candidate RFC against the caller's blind-index ownership data.
type RFCOwnership interface {
	Owns(ctx context.Context, userID, rfc string) (bool, error)
}

// Classification is the model's untrusted category suggestion.
type Classification struct {
	CategoryCode string  `json:"category_code"`
	Confidence   float64 `json:"confidence"`
}

// CategoryClassifier maps a description to one catalog key.
type CategoryClassifier interface {
	Classify(ctx context.Context, description string, catalogCodes []string, model string) (Classification, domain.Usage, error)
}

// GroundingPassage is a verified candidate passage shown to the grounded classifier.
type GroundingPassage struct {
	ID          string
	Text        string
	ContentHash string
}

// GroundedClassification is untrusted structured output constrained to candidates.
type GroundedClassification struct {
	CategoryCode string              `json:"category_code"`
	Confidence   float64             `json:"confidence"`
	ActivityLink domain.ActivityLink `json:"activity_link"`
	PassageIDs   []string            `json:"passage_ids"`
}

// GroundedClassifier classifies while selecting only request-scoped passage IDs.
type GroundedClassifier interface {
	ClassifyGrounded(ctx context.Context, description, activityLabel string, catalogCodes []string, passages []GroundingPassage, model string) (GroundedClassification, domain.Usage, error)
}

// TaxpayerActivity reads the confirmed activity label used as untrusted prompt context.
type TaxpayerActivity interface {
	Activity(ctx context.Context, userID, taxpayerID string) (label string, code string, ok bool, err error)
}

// RuleLegalRefs resolves CPA-curated article keys in the active corpus year.
type RuleLegalRefs interface {
	Refs(ctx context.Context, category, regime string, fiscalYear int) ([]string, error)
}

// LegalPassage is a corpus passage with citation metadata read from storage.
type LegalPassage struct {
	ID, Text, ContentHash, Document, Reference, OfficialURL, Version string
	PublishedOn                                                      time.Time
}

// PassageReader searches and resolves only active corpus passages.
type PassageReader interface {
	Search(ctx context.Context, query string, fiscalYear, limit int) ([]LegalPassage, error)
	LookupByKey(ctx context.Context, fiscalYear int, passageKey string) (LegalPassage, bool, error)
	ActiveVersion(ctx context.Context, fiscalYear int) (string, bool, error)
}

// GroundingFlag reports the effective state of module_legalgrounding.
type GroundingFlag interface {
	Enabled(ctx context.Context, module string) bool
}

// AdviceRules is the consumer port to expenses' taxpayer context and rules query.
type AdviceRules interface {
	Context(ctx context.Context, userID, taxpayerID string, regime fiscal.RegimeCode, paidOn fiscal.Date) ([]string, error)
	Facts(ctx context.Context, input AdviceFactsInput) (domain.AdviceFacts, error)
}

// AdviceFactsInput is the minimal expense facts required to evaluate a category.
type AdviceFactsInput struct {
	UserID, TaxpayerID string
	Regime             fiscal.RegimeCode
	CategoryCode       string
	AmountCents        int64
	PaymentMethod      string
	HasCFDI            bool
	PaidOn             fiscal.Date
}
