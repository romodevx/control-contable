package domain

import "github.com/romodevx/cuentla/backend/internal/kernel/textnorm"

// NormalizeText folds accents and collapses whitespace using the corpus search convention.
func NormalizeText(text string) string {
	return textnorm.NormalizeText(text)
}
