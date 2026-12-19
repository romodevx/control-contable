// Package domain defines legal corpus search contracts and pure text rules.
package domain

import (
	"strings"
	"unicode"

	"golang.org/x/text/unicode/norm"
)

// NormalizeText lowercases text, folds accents, collapses whitespace to one
// ASCII space, and trims the result. Ingest and search queries share this rule.
func NormalizeText(text string) string {
	decomposed := norm.NFD.String(strings.ToLower(text))
	var normalized strings.Builder
	normalized.Grow(len(decomposed))
	for _, r := range decomposed {
		if !unicode.Is(unicode.Mn, r) {
			normalized.WriteRune(r)
		}
	}
	return strings.Join(strings.Fields(normalized.String()), " ")
}
