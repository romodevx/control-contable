package domain

import (
	"strings"
	"unicode/utf8"

	"golang.org/x/text/unicode/norm"

	"github.com/romodevx/control-contable/backend/internal/platform/usertext"
)

// MaxEconomicActivityLabelLength matches the contract's rune limit.
const MaxEconomicActivityLabelLength = 80

// EconomicActivity is a user-confirmed activity selection. Its code must be
// checked against the active catalog by the use case before persistence.
type EconomicActivity struct {
	code  string
	label string
}

// NewEconomicActivity validates the catalog code shape and normalizes label.
func NewEconomicActivity(code, rawLabel string) (EconomicActivity, error) {
	if len(code) < 1 || len(code) > 12 {
		return EconomicActivity{}, ErrInvalidActivity
	}
	for _, r := range code {
		if (r < '0' || r > '9') && (r < 'A' || r > 'Z') {
			return EconomicActivity{}, ErrInvalidActivity
		}
	}
	if !utf8.ValidString(rawLabel) {
		return EconomicActivity{}, ErrInvalidActivity
	}
	label := norm.NFC.String(strings.TrimSpace(rawLabel))
	length := utf8.RuneCountInString(label)
	if length == 0 || length > MaxEconomicActivityLabelLength {
		return EconomicActivity{}, ErrInvalidActivity
	}
	if usertext.HasInvisible(label) {
		return EconomicActivity{}, ErrActivityInvisible
	}
	return EconomicActivity{code: code, label: label}, nil
}

// Code returns the selected catalog code.
func (a EconomicActivity) Code() string { return a.code }

// Label returns the normalized user-confirmed label.
func (a EconomicActivity) Label() string { return a.label }

// IsZero reports whether the activity is unset.
func (a EconomicActivity) IsZero() bool { return a.code == "" }
