package domain

import "github.com/romodevx/control-contable/backend/internal/kernel/textnorm"

// NormalizeText folds accents and collapses whitespace using the corpus search convention.
func NormalizeText(text string) string {
	return textnorm.NormalizeText(text)
}
