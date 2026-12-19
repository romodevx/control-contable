package domain

import (
	"context"
	"errors"
)

// MaxSearchResults is the candidate cap defined by the legal corpus spec.
const MaxSearchResults = 8

// Fiscal-year bounds match corpus_versions_fiscal_year_range in the schema.
const (
	MinFiscalYear = 2000
	MaxFiscalYear = 2200
)

var (
	// ErrInvalidLimit reports a requested or configured limit outside 1–8.
	ErrInvalidLimit = errors.New("legalcorpus: search limit must be between 1 and configured maximum")
	// ErrInvalidYear reports a fiscal year outside the database's supported range.
	ErrInvalidYear = errors.New("legalcorpus: fiscal year outside the database's supported range")
)

// SearchFilter scopes a query to one fiscal year and optionally selected
// official document codes.
type SearchFilter struct {
	FiscalYear    int
	DocumentCodes []string
}

// Passage is a search result whose citation fields are read from the corpus.
type Passage struct {
	PassageKey   string
	Reference    string
	Text         string
	ContentHash  string
	DocumentCode string
	OfficialURL  string
	PublishedOn  string
	Version      string
}

// PassageSearch returns a bounded ranked set from the active fiscal-year
// corpus version.
type PassageSearch interface {
	Search(ctx context.Context, query string, filter SearchFilter, limit int) ([]Passage, error)
}

// PassageLookup resolves a stable passage key only in the active version for a fiscal year.
type PassageLookup interface {
	LookupByKey(ctx context.Context, fiscalYear int, passageKey string) (Passage, bool, error)
}
