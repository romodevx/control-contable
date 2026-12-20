// Package userhash is the keyed user hash the subscriptions module writes in logs and
// matches against REVENUECAT_SANDBOX_ALLOWED_USERS (threat model T7): a user id never
// appears in a subscriptions log line.
package userhash

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"strings"

	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
)

const (
	// minKey is the shortest accepted pepper (crypto.MinPepperSize).
	minKey = 32
	// hashHex is the printed length: 128 bits.
	hashHex = 32
	// derivation separates this key from every other use of the pepper.
	derivation = "control-contable/subscriptions/user-hash/v1"
	// devDerivationLabel keys the dev stack only, where no pepper is configured.
	devDerivationLabel = "control-contable-dev-subscriptions-user-hash-v1"
)

// Hasher implements usecase.UserHasher.
type Hasher struct {
	key []byte
}

// New derives the hash key from pepper (PUSH_TOKEN_INDEX_PEPPER in the API and the
// worker) with HMAC domain separation, so the hash says nothing about the push token
// index and needs no new secret.
func New(pepper []byte) (Hasher, error) {
	if len(pepper) < minKey {
		return Hasher{}, errors.New("userhash: the pepper must hold at least 32 bytes")
	}
	mac := hmac.New(sha256.New, pepper)
	_, _ = mac.Write([]byte(derivation))
	return Hasher{key: mac.Sum(nil)}, nil
}

// NewDev is the dev stack's fixed hasher.
func NewDev() Hasher {
	h, _ := New([]byte(devDerivationLabel))
	return h
}

// Hash implements usecase.UserHasher.
func (h Hasher) Hash(user domain.UserID) string {
	mac := hmac.New(sha256.New, h.key)
	_, _ = mac.Write([]byte(strings.ToLower(string(user))))
	return hex.EncodeToString(mac.Sum(nil))[:hashHex]
}
