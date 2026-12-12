package main

import (
	"log/slog"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

func TestNewAIQuotaModuleRequiresModelPrices(t *testing.T) {
	cfg := config.AI{ExtractModel: "claude-haiku-5-5", EscalationModel: "unpriced", Prices: config.DefaultAIPrices()}
	_, err := newAIQuotaModule(aiQuotaWiring{config: cfg, tx: noopTx{}, clock: clock.NewFixed(time.Now()), logger: slog.Default()})
	require.ErrorContains(t, err, "AI_PRICES")
	require.ErrorContains(t, err, "unpriced")
}
