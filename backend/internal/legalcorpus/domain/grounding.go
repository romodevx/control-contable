package domain

import (
	"errors"
	"strings"
)

// ErrInvalidCitation reports an empty or malformed stable citation reference.
var ErrInvalidCitation = errors.New("legalcorpus: invalid citation")

// Citation is the model's request-scoped reference to a stored passage.
// ContentHash binds the reference to the exact content supplied to the model.
type Citation struct {
	ID          string
	ContentHash string
}

// NewCitation creates a citation reference with a stable passage key and hash.
func NewCitation(id, contentHash string) (Citation, error) {
	if strings.TrimSpace(id) == "" || strings.TrimSpace(contentHash) == "" {
		return Citation{}, ErrInvalidCitation
	}
	return Citation{ID: id, ContentHash: contentHash}, nil
}

// ValidFor verifies membership, active-version resolution and content identity.
func (c Citation) ValidFor(isCandidate, resolvesInActiveVersion bool, storedHash string) bool {
	return c.ID != "" && isCandidate && resolvesInActiveVersion && c.ContentHash == storedHash
}
