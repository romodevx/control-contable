// Package domain defines legal corpus search contracts and pure text rules.
package domain

import "github.com/romodevx/control-contable/backend/internal/kernel/textnorm"

// NormalizeText lowercases text, folds accents, collapses whitespace to one
// ASCII space, and trims the result. Ingest and search queries share this rule.
func NormalizeText(text string) string {
	return textnorm.NormalizeText(text)
}
