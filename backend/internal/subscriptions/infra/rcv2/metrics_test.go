package rcv2

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// logLines decodes the JSON log lines whose event is event.
func logLines(t *testing.T, buf *bytes.Buffer, event string) []map[string]any {
	t.Helper()
	var out []map[string]any
	for _, line := range strings.Split(strings.TrimSpace(buf.String()), "\n") {
		if line == "" {
			continue
		}
		var entry map[string]any
		require.NoError(t, json.Unmarshal([]byte(line), &entry), line)
		if entry["event"] == event {
			out = append(out, entry)
		}
	}
	return out
}

func jsonLogger(buf *bytes.Buffer) *slog.Logger {
	return slog.New(slog.NewJSONHandler(buf, nil))
}

func TestGetSnapshot_logsOneReadLinePerSnapshot(t *testing.T) {
	ok := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case strings.HasSuffix(r.URL.Path, "/customers/user"):
			_, _ = io.WriteString(w, `{"id":"user"}`)
		default:
			_, _ = io.WriteString(w, `{"items":[],"next_page":null}`)
		}
	}))
	defer ok.Close()
	missing := httptest.NewServer(http.NotFoundHandler())
	defer missing.Close()
	failing := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusBadGateway)
	}))
	defer failing.Close()

	tests := []struct {
		name   string
		client func(t *testing.T) *Client
		result string
	}{
		{"ok", func(t *testing.T) *Client { return testClient(t, ok, nil) }, "ok"},
		{"not found", func(t *testing.T) *Client { return testClient(t, missing, nil) }, "not_found"},
		{"error", func(t *testing.T) *Client { return testClient(t, failing, nil) }, "error"},
		{"budget spent", func(t *testing.T) *Client {
			return newClient("key", "proj", productionOrigin(), roundTripFunc(func(*http.Request) (*http.Response, error) {
				t.Fatal("no request when the budget denies")
				return nil, nil
			}), &budgetStub{wait: time.Second}, time.Now, func(time.Duration) time.Duration { return 0 }, noSleep, 10)
		}, "budget_spent"},
		{"circuit open", func(t *testing.T) *Client {
			c := testClient(t, ok, nil)
			c.openUntil = time.Date(2027, 1, 1, 0, 0, 0, 0, time.UTC)
			return c
		}, "circuit_open"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			var buf bytes.Buffer
			c := tt.client(t).WithLogger(jsonLogger(&buf))

			_, _ = c.GetSnapshot(context.Background(), "user-secret-id", PurposeSweep)

			lines := logLines(t, &buf, "revenuecat_read")
			require.Len(t, lines, 1, buf.String())
			assert.Equal(t, "sweep", lines[0]["purpose"])
			assert.Equal(t, tt.result, lines[0]["result"])
			assert.Contains(t, lines[0], "latency_ms")
			assert.NotContains(t, buf.String(), "user-secret-id", "never the customer id")
		})
	}
}

func TestCircuitState_logsOpenAndClose(t *testing.T) {
	var fail bool
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if fail {
			w.WriteHeader(http.StatusInternalServerError)
			return
		}
		_, _ = io.WriteString(w, `{"items":[],"next_page":null,"id":"user"}`)
	}))
	defer server.Close()
	now := time.Date(2026, 12, 19, 12, 0, 0, 0, time.UTC)
	var buf bytes.Buffer
	c := testClient(t, server, nil).WithLogger(jsonLogger(&buf))
	c.now = func() time.Time { return now }

	fail = true
	for range 3 {
		_, _ = c.GetSnapshot(context.Background(), "user", PurposeSync)
	}
	opened := logLines(t, &buf, "revenuecat_circuit_state")
	require.Len(t, opened, 1, buf.String())
	assert.Equal(t, "open", opened[0]["state"])

	fail = false
	now = now.Add(breakerCooldown + time.Second)
	_, err := c.GetSnapshot(context.Background(), "user", PurposeSync)
	require.NoError(t, err)

	states := logLines(t, &buf, "revenuecat_circuit_state")
	require.Len(t, states, 2, buf.String())
	assert.Equal(t, "closed", states[1]["state"])
}

func TestSharedBudget_logsTheSpentShare(t *testing.T) {
	tests := []struct {
		name    string
		share   *bucketStub
		total   *bucketStub
		purpose Purpose
		want    string
	}{
		{"sync share", &bucketStub{deny: true}, &bucketStub{}, PurposeSync, "sync"},
		{"reserved share", &bucketStub{deny: true}, &bucketStub{}, PurposeWebhook, "reserved"},
		{"sweep share", &bucketStub{deny: true}, &bucketStub{}, PurposeSweep, "sweep"},
		{"total", &bucketStub{}, &bucketStub{deny: true}, PurposeReconcile, "total"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			var buf bytes.Buffer
			b := newSharedBudget(tt.total, tt.share, tt.share, tt.share).WithLogger(jsonLogger(&buf))

			allowed, _, err := b.Take(context.Background(), tt.purpose)

			require.NoError(t, err)
			require.False(t, allowed)
			lines := logLines(t, &buf, "revenuecat_budget_spent")
			require.Len(t, lines, 1)
			assert.Equal(t, tt.want, lines[0]["share"])
			assert.Equal(t, string(tt.purpose), lines[0]["purpose"])
		})
	}

	var buf bytes.Buffer
	allowed, _, err := newSharedBudget(&bucketStub{}, &bucketStub{}, &bucketStub{}, &bucketStub{}).WithLogger(jsonLogger(&buf)).
		Take(context.Background(), PurposeSync)
	require.NoError(t, err)
	require.True(t, allowed)
	assert.Empty(t, buf.String(), "a granted token logs nothing")
}
