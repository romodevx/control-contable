package userhash_test

import (
	"crypto/rand"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/userhash"
)

const user = domain.UserID("0199d4a2-7c1e-7b3a-9f10-2c5e8a1b4d01")

func TestHasher(t *testing.T) {
	pepper := make([]byte, 32)
	_, _ = rand.Read(pepper)
	h, err := userhash.New(pepper)
	require.NoError(t, err)

	got := h.Hash(user)
	assert.Len(t, got, 32, "128 bits, hex")
	assert.Equal(t, got, h.Hash(user), "deterministic: logs correlate and the allowlist matches")
	assert.Equal(t, got, h.Hash(domain.UserID("0199D4A2-7C1E-7B3A-9F10-2C5E8A1B4D01")), "case-insensitive id")
	assert.NotContains(t, got, "0199d4a2")

	other := make([]byte, 32)
	_, _ = rand.Read(other)
	h2, err := userhash.New(other)
	require.NoError(t, err)
	assert.NotEqual(t, got, h2.Hash(user), "keyed: not computable without the pepper")

	_, err = userhash.New(make([]byte, 8))
	require.Error(t, err, "a short key is refused")
}

func TestDevHasherIsFixed(t *testing.T) {
	a, b := userhash.NewDev(), userhash.NewDev()
	assert.Equal(t, a.Hash(user), b.Hash(user))
}
