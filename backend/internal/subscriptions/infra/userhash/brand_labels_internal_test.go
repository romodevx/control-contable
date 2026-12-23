package userhash

import (
	"testing"

	"github.com/stretchr/testify/assert"
)

// The product is Kontla (ADR-0020, amended before launch): derivation labels
// carry its name. A label is part of every derived value; change it only
// with a new version suffix.
func TestBrandLabels(t *testing.T) {
	t.Parallel()
	assert.Equal(t, "kontla/subscriptions/user-hash/v1", derivation)
	assert.Equal(t, "kontla-dev-subscriptions-user-hash-v1", devDerivationLabel)
}
