//go:build integration

package main

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"log/slog"
	"maps"
	"net/http"
	"net/http/httptest"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/adapter/http/contracttest"
	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
	"github.com/romodevx/control-contable/backend/internal/platform/flags/flagtest"
	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/internal/platform/ratelimit/ratelimitpg"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/rcfake"
)

// Contract tests of receiveRevenueCatWebhook (M7-3.3, ADR-0019 D2/D4/D5/D6) through
// the real composition root: Postgres as cc_app and cc_webhook, the dev RevenueCat
// fake behind httptest (never the real API), and runtime-generated secrets.

var subscriptionsModules = []string{"module_auth", "module_subscriptions"}

type webhookEnv struct {
	contractEnv
	c       *contracttest.Contract
	fake    *rcfake.Fake
	bearer  string
	signing string
	webhook *sql.DB // cc_webhook, to read the inbox and the mirror
}

func newWebhookEnv(t *testing.T) webhookEnv {
	t.Helper()
	fake := rcfake.New()
	server := httptest.NewServer(fake)
	t.Cleanup(server.Close)
	e := webhookEnv{c: contracttest.Load(t), fake: fake, bearer: rand.Text(), signing: rand.Text()}
	e.contractEnv = newContractEnv(t, pingOK{}, func(w *contractWiring) {
		w.subscriptions = func(t *testing.T, pg *pgtest.Database, app *sql.DB, limits *ratelimitpg.Store, logger *slog.Logger) subscriptionsModule {
			e.webhook = pg.Connect(t, pgtest.RoleWebhook)
			module, err := newSubscriptionsModule(subscriptionsWiring{
				env: config.EnvDev, webhookPool: e.webhook, appPool: app, limits: limits, logger: logger, now: time.Now,
				cfg: config.Subscriptions{
					Enabled: true, Mode: "fake", FakeBaseURL: server.URL, ProjectID: rcfake.DefaultProjectID,
					EntitlementID: "pro", ProductPeriods: map[string]string{"cc_pro_monthly": "monthly"},
					AcceptedEnvironments: []string{"SANDBOX"},
					WebhookAuth:          config.NewSecret(e.bearer), SigningSecret: config.NewSecret(e.signing),
				},
			})
			require.NoError(t, err)
			require.True(t, module.configured())
			return module
		}
	})
	e.apply(t, subscriptionsModules, allOn(subscriptionsModules))
	return e
}

func (e webhookEnv) sign(body string, at time.Time) string {
	ts := strconv.FormatInt(at.Unix(), 10)
	mac := hmac.New(sha256.New, []byte(e.signing))
	mac.Write([]byte(ts + "." + body))
	return "t=" + ts + ",v1=" + hex.EncodeToString(mac.Sum(nil))
}

func (e webhookEnv) webhookRequest(body, bearer, signature string) *http.Request {
	req := httptest.NewRequest(http.MethodPost, "/v1/webhooks/revenuecat", strings.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	req.RemoteAddr = contractClientAddr
	if bearer != "" {
		req.Header.Set("Authorization", "Bearer "+bearer)
	}
	if signature != "" {
		req.Header.Set("X-RevenueCat-Webhook-Signature", signature)
	}
	return req
}

// deliver posts body signed as RevenueCat would and checks the answer against the contract.
func (e webhookEnv) deliver(t *testing.T, body string) *httptest.ResponseRecorder {
	t.Helper()
	return e.c.ServeOp(t, contracttest.Op("receiveRevenueCatWebhook"), e.handler, e.webhookRequest(body, e.bearer, e.sign(body, time.Now())))
}

func webhookBody(id, userID, extra string) string {
	return `{"api_version":"1.0","event":{"id":"` + id + `","type":"INITIAL_PURCHASE","app_user_id":"` + userID +
		`","aliases":["` + userID + `"],"environment":"SANDBOX","event_timestamp_ms":` +
		strconv.FormatInt(time.Now().UnixMilli(), 10) + `,"product_id":"cc_pro_monthly"` + extra + `}}`
}

func (e webhookEnv) purchase(userID string) {
	ends := time.Now().Add(30 * 24 * time.Hour)
	e.fake.SetCustomer(rcfake.Customer{ID: userID, Aliases: []string{userID}, Subscriptions: []rcfake.FakeSubscription{{
		ID: "sub_" + userID[24:], OriginalCustomerID: userID, ProductID: "cc_pro_monthly", EntitlementLookupKey: "pro",
		Store: "app_store", Environment: "sandbox", Status: "active", GivesAccess: true, EndsAt: &ends, WillRenew: true,
	}}})
}

type storedEvent struct {
	projection map[string]any
	digest     []byte
	outcome    string
}

func (e webhookEnv) event(t *testing.T, id string) storedEvent {
	t.Helper()
	var s storedEvent
	var raw []byte
	require.NoError(t, e.webhook.QueryRowContext(t.Context(),
		`SELECT projection, body_sha256, coalesce(outcome, '') FROM revenuecat_events WHERE event_id = $1`, id).
		Scan(&raw, &s.digest, &s.outcome))
	require.NoError(t, json.Unmarshal(raw, &s.projection))
	return s
}

func (e webhookEnv) proEndsAt(t *testing.T, userID string) (time.Time, bool) {
	t.Helper()
	var ends time.Time
	err := pgtest.AsUser(t.Context(), e.webhook, userID, func(tx *sql.Tx) error {
		return tx.QueryRowContext(t.Context(), `SELECT ends_at FROM entitlements WHERE user_id = $1 AND kind = 'pro'`, userID).Scan(&ends)
	})
	if errors.Is(err, sql.ErrNoRows) {
		return time.Time{}, false
	}
	require.NoError(t, err)
	return ends, true
}

func TestContract_receiveRevenueCatWebhook(t *testing.T) {
	env := newWebhookEnv(t)
	user := env.signUp(t, signUpEmail, acceptableSample).User.Id.String()

	flagtest.OnOff(t, "module_subscriptions", func(t *testing.T, f flagtest.Static, on bool) {
		env.apply(t, subscriptionsModules, f)
		if !on {
			// OFF answers 404 before authentication: even a valid delivery is hidden.
			body := webhookBody("evt-off", user, "")
			flagtest.AssertHidden(t, env.deliver(t, body))
			flagtest.AssertHidden(t, env.do(env.webhookRequest(body, "", "")))
			return
		}

		t.Run("200: stored as projection + digest and processed inline", func(t *testing.T) {
			env.purchase(user)
			body := webhookBody("evt-1", user, `,"subscriber_attributes":{"$email":{"value":"ana@example.mx"}},"price":99.99,"country_code":"MX"`)

			rec := env.deliver(t, body)

			require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
			assert.Equal(t, "no-store", rec.Header().Get("Cache-Control"))
			assert.Empty(t, rec.Body.String())
			stored := env.event(t, "evt-1")
			sum := sha256.Sum256([]byte(body))
			assert.Equal(t, sum[:], stored.digest, "the digest of the verified raw bytes")
			assert.Equal(t, "processed", stored.outcome)
			keys := slices.Sorted(maps.Keys(stored.projection))
			assert.Equal(t, []string{"aliases", "app_user_id", "environment", "event_timestamp_ms", "id", "product_id", "type"}, keys,
				"storage minimization: dropped fields never reach the inbox")
			_, holds := env.proEndsAt(t, user)
			assert.True(t, holds, "the pull granted pro")
		})
		t.Run("200: a duplicate event id is a no-op", func(t *testing.T) {
			rec := env.deliver(t, webhookBody("evt-1", user, ""))
			require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
		})
		t.Run("200: RevenueCat down is stored for our retry (D6)", func(t *testing.T) {
			env.fake.QueueFault("/v2/projects/"+rcfake.DefaultProjectID+"/customers/"+user, rcfake.Fault{Status: http.StatusServiceUnavailable})
			env.fake.QueueFault("/v2/projects/"+rcfake.DefaultProjectID+"/customers/"+user, rcfake.Fault{Status: http.StatusServiceUnavailable})

			rec := env.deliver(t, webhookBody("evt-down", user, ""))

			require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
			assert.Equal(t, "failed_upstream", env.event(t, "evt-down").outcome)
		})
		t.Run("400: valid contract, nothing to store (no environment)", func(t *testing.T) {
			body := strings.Replace(webhookBody("evt-noenv", user, ""), `"environment":"SANDBOX",`, "", 1)
			rec := env.deliver(t, body)
			require.Equal(t, http.StatusBadRequest, rec.Code, rec.Body.String())
			assert.Equal(t, gen.ErrorCodeValidationFailed, decodeError(t, rec).Error.Code)
		})
		t.Run("400: missing event id", func(t *testing.T) {
			body := strings.Replace(webhookBody("x", user, ""), `"id":"x",`, "", 1)
			rec := env.deliver(t, body)
			require.Equal(t, http.StatusBadRequest, rec.Code, rec.Body.String())
		})
		t.Run("413: body over 64 KiB", func(t *testing.T) {
			body := webhookBody("evt-big", user, `,"padding":"`+strings.Repeat("x", 64<<10)+`"`)
			rec := env.deliver(t, body)
			require.Equal(t, http.StatusRequestEntityTooLarge, rec.Code, rec.Body.String())
			assert.Equal(t, gen.ErrorCodePayloadTooLarge, decodeError(t, rec).Error.Code)
		})
		t.Run("401: one identical answer for every authentication failure", func(t *testing.T) {
			body := webhookBody("evt-auth", user, "")
			now := time.Now()
			valid := env.sign(body, now)
			cases := map[string]*http.Request{
				"no bearer":                 env.webhookRequest(body, "", valid),
				"wrong bearer":              env.webhookRequest(body, rand.Text(), valid),
				"no signature":              env.webhookRequest(body, env.bearer, ""),
				"malformed signature":       env.webhookRequest(body, env.bearer, "t=abc,v1=zz"),
				"signature over 256 chars":  env.webhookRequest(body, env.bearer, valid+","+strings.Repeat("v1=00,", 50)),
				"stale signature":           env.webhookRequest(body, env.bearer, env.sign(body, now.Add(-6*time.Minute))),
				"signature of another body": env.webhookRequest(body, env.bearer, env.sign(body+" ", now)),
			}
			var first string
			for name, req := range cases {
				rec := env.c.ServeOp(t, contracttest.Op("receiveRevenueCatWebhook"), env.handler, req)
				require.Equal(t, http.StatusUnauthorized, rec.Code, name)
				assert.Equal(t, `Bearer realm="control-contable"`, rec.Header().Get("WWW-Authenticate"), name)
				var body gen.ErrorResponse
				require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &body), name)
				answer := string(body.Error.Code) + "|" + body.Error.Message
				if first == "" {
					first = answer
				}
				assert.Equal(t, first, answer, "%s: no oracle on which check failed", name)
			}
			var stored int
			require.NoError(t, env.webhook.QueryRowContext(t.Context(),
				`SELECT count(*) FROM revenuecat_events WHERE event_id = 'evt-auth'`).Scan(&stored))
			assert.Zero(t, stored, "nothing unauthenticated is stored")
		})
	})
}

// Threat model T7/T13: webhook logs carry codes and keyed hashes only; never the user
// id, a secret, the signature, the digest or a body field.
func TestContract_receiveRevenueCatWebhook_logsNoSecretsOrIdentifiers(t *testing.T) {
	env := newWebhookEnv(t)
	user := env.signUp(t, "lia.mora@example.mx", acceptableSample).User.Id.String()
	env.purchase(user)
	logsBefore := len(env.logs.String())
	body := webhookBody("evt-logs", user, `,"subscriber_attributes":{"$email":{"value":"lia.mora@example.mx"}}`)
	signature := env.sign(body, time.Now())

	rec := env.do(env.webhookRequest(body, env.bearer, signature))
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	env.fake.QueueFault("/v2/projects/"+rcfake.DefaultProjectID+"/customers/"+user, rcfake.Fault{Status: http.StatusServiceUnavailable})
	env.fake.QueueFault("/v2/projects/"+rcfake.DefaultProjectID+"/customers/"+user, rcfake.Fault{Status: http.StatusServiceUnavailable})
	require.Equal(t, http.StatusOK, env.deliver(t, webhookBody("evt-logs-2", user, "")).Code)
	require.Equal(t, http.StatusUnauthorized, env.do(env.webhookRequest(body, rand.Text(), signature)).Code)

	logs := env.logs.String()[logsBefore:]
	require.Contains(t, logs, "webhook_auth_failed", "the capture saw the webhook's lines")
	require.Contains(t, logs, "subscription_event_retry")
	sum := sha256.Sum256([]byte(body))
	for name, secret := range map[string]string{
		"user id": user, "bearer": env.bearer, "signing secret": env.signing, "signature": signature,
		"digest": hex.EncodeToString(sum[:]), "email": "lia.mora@example.mx",
	} {
		assert.NotContains(t, logs, secret, name)
	}
}
