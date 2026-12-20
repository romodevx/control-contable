package webhookauth_test

import (
	"bytes"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/subscriptions/adapter/http/webhookauth"
)

type authFailureLine struct {
	Event      string `json:"event"`
	Reason     string `json:"reason"`
	Suppressed int    `json:"suppressed"`
}

// Security review M7 L2: a flood of bad deliveries must not drive log volume. Every
// failure up to LogBurst per LogWindow is logged (so the > 20 / 5 min alert, which
// counts lines, sees each one), then at most one line per LogInterval carries how many
// were not logged since the previous line; summed, the lines account for every failure.
func TestAuthenticateSamplesFailureLogs(t *testing.T) {
	now := time.Unix(1_800_000_000, 0)
	var logs bytes.Buffer
	auth, err := webhookauth.New(webhookauth.Config{
		Bearer: randomBytes(t, 32), MaxBodyBytes: 1024,
		Now:    func() time.Time { return now },
		Logger: slog.New(slog.NewJSONHandler(&logs, nil)),
	})
	require.NoError(t, err)
	handler := auth.Authenticate(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {}))
	fail := func(n int) {
		for range n {
			req := httptest.NewRequest(http.MethodPost, "/webhook", strings.NewReader("{}"))
			req.Header.Set("Authorization", "Bearer wrong")
			rec := httptest.NewRecorder()
			handler.ServeHTTP(rec, req)
			require.Equal(t, http.StatusUnauthorized, rec.Code, "every failure is still refused")
		}
	}
	lines := func() []authFailureLine {
		var out []authFailureLine
		for _, raw := range strings.Split(strings.TrimSpace(logs.String()), "\n") {
			if raw == "" {
				continue
			}
			var line authFailureLine
			require.NoError(t, json.Unmarshal([]byte(raw), &line))
			require.Equal(t, "webhook_auth_failed", line.Event)
			require.Equal(t, "bearer", line.Reason)
			out = append(out, line)
		}
		logs.Reset()
		return out
	}

	fail(webhookauth.LogBurst + 75)
	burst := lines()
	require.Len(t, burst, webhookauth.LogBurst, "the burst is logged line by line, the rest is held back")
	for _, line := range burst {
		assert.Zero(t, line.Suppressed)
	}

	now = now.Add(webhookauth.LogInterval - time.Second)
	fail(10)
	assert.Empty(t, lines(), "still inside the interval")

	now = now.Add(time.Second)
	fail(3)
	sampled := lines()
	require.Len(t, sampled, 1, "one line per interval past the burst")
	assert.Equal(t, 75+10, sampled[0].Suppressed, "the line counts what was held back before it")

	now = now.Add(webhookauth.LogWindow)
	fail(1)
	fresh := lines()
	require.Len(t, fresh, 1, "a new window logs again at once")
	assert.Equal(t, 2, fresh[0].Suppressed, "carrying the previous window's remainder")

	total := 0
	for _, line := range append(append(burst, sampled...), fresh...) {
		total += 1 + line.Suppressed
	}
	assert.Equal(t, webhookauth.LogBurst+75+10+3+1, total, "lines plus suppressed counts account for every failure")
}

// FOLLOW-UPS row 128 (N1): each failure reason has its own sampler, so a bad-bearer
// flood cannot hide the signature failures a botched signing-secret rotation causes.
func TestAuthenticateSamplesEachReasonIndependently(t *testing.T) {
	now := time.Unix(1_800_000_000, 0)
	var logs bytes.Buffer
	bearer := randomBytes(t, 32)
	auth, err := webhookauth.New(webhookauth.Config{
		Bearer: bearer, SigningSecret: randomBytes(t, 32), RequireSignature: true, MaxBodyBytes: 1024,
		Now:    func() time.Time { return now },
		Logger: slog.New(slog.NewJSONHandler(&logs, nil)),
	})
	require.NoError(t, err)
	handler := auth.Authenticate(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {}))
	send := func(authorization, signature string) {
		req := httptest.NewRequest(http.MethodPost, "/webhook", strings.NewReader("{}"))
		req.Header.Set("Authorization", authorization)
		if signature != "" {
			req.Header.Set(webhookauth.HeaderSignature, signature)
		}
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		require.Equal(t, http.StatusUnauthorized, rec.Code)
	}
	countByReason := func() map[string]int {
		out := map[string]int{}
		for _, raw := range strings.Split(strings.TrimSpace(logs.String()), "\n") {
			if raw == "" {
				continue
			}
			var line authFailureLine
			require.NoError(t, json.Unmarshal([]byte(raw), &line))
			out[line.Reason]++
		}
		logs.Reset()
		return out
	}

	for range webhookauth.LogBurst * 4 {
		send("Bearer wrong", "")
	}
	require.Equal(t, map[string]int{"bearer": webhookauth.LogBurst}, countByReason(), "the bearer flood exhausts only its own burst")

	forged := "t=" + strconv.FormatInt(now.Unix(), 10) + ",v1=" + strings.Repeat("0", 64)
	for range 3 {
		send("Bearer "+string(bearer), forged)
	}
	send("Bearer "+string(bearer), "garbage")
	assert.Equal(t, map[string]int{"signature_mismatch": 3, "signature_malformed": 1}, countByReason(),
		"signature failures are logged line by line despite the bearer flood")
}
