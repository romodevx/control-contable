package domain

import (
	"strings"
	"unicode"

	"golang.org/x/text/unicode/norm"
)

// NormalizeText folds accents and collapses whitespace using the corpus search convention.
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
