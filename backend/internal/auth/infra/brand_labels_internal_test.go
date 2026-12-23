package infra

import (
	"testing"

	"github.com/stretchr/testify/assert"
)

// The product is Kontla (ADR-0020, amended before launch): derivation labels
// carry its name. A label is part of every derived value; change it only
// with a new version suffix.
func TestBrandLabels(t *testing.T) {
	t.Parallel()
	assert.Equal(t, "kontla", AccessTokenIssuer)
	assert.Equal(t, "kontla-api", AccessTokenAudience)
}
