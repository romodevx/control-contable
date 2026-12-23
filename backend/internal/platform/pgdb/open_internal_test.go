package pgdb

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// The kt_webhook pool bounds every statement, the advisory lock wait included
// (ADR-0019 D3: the locked transaction has a 2 s statement timeout).
func TestConnConfigStatementTimeout(t *testing.T) {
	cfg, settings, err := connConfig("postgres://kt_webhook@127.0.0.1:1/db", []PoolOption{WithStatementTimeout(2 * time.Second)})
	require.NoError(t, err)
	assert.Equal(t, "2000", cfg.RuntimeParams["statement_timeout"])
	assert.Equal(t, DefaultMaxOpenConns, settings.maxOpen)

	cfg, _, err = connConfig("postgres://kt_app@127.0.0.1:1/db", nil)
	require.NoError(t, err)
	assert.NotContains(t, cfg.RuntimeParams, "statement_timeout", "no timeout unless asked")
}
