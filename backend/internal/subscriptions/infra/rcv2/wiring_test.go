package rcv2

import (
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Carry M7-2 W2: the dev base URL is honoured only in fake mode (APP_ENV=dev); a live
// process always reads RevenueCat's fixed origin through the shared budget.
func TestNewForMode(t *testing.T) {
	budget := &budgetStub{allowed: true}

	live, err := NewForMode(ModeConfig{Mode: "live", AppEnv: "dev", FakeBaseURL: "http://127.0.0.1:8099", APIKey: "k", ProjectID: "p"}, budget)
	require.NoError(t, err)
	assert.Equal(t, productionHost, live.origin.Host, "live mode ignores any base URL, even in dev")

	fake, err := NewForMode(ModeConfig{Mode: "fake", AppEnv: "dev", FakeBaseURL: "http://127.0.0.1:8099", ProjectID: "p"}, budget)
	require.NoError(t, err)
	assert.Equal(t, "127.0.0.1:8099", fake.origin.Host)
	assert.NotEmpty(t, fake.apiKey, "the fake needs no real key")

	_, err = NewForMode(ModeConfig{Mode: "fake", AppEnv: "staging", FakeBaseURL: "http://127.0.0.1:8099", ProjectID: "p"}, budget)
	require.Error(t, err, "fake mode outside dev is refused")

	_, err = NewForMode(ModeConfig{Mode: "live", AppEnv: "production", ProjectID: "p"}, budget)
	require.Error(t, err, "live mode needs the API key")
}
