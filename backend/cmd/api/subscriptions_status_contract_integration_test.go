//go:build integration

package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/adapter/http/contracttest"
	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	"github.com/romodevx/control-contable/backend/internal/platform/flags/flagtest"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/rcfake"
)

// Contract tests of getSubscription and syncSubscription (M7-4.1, M7-4.2) through the
// real composition root, over the dev RevenueCat fake (never the real API).

func (e webhookEnv) getSubscription(t *testing.T, token string) *httptest.ResponseRecorder {
	t.Helper()
	return e.c.ServeOp(t, contracttest.Op("getSubscription"), e.handler, e.send(http.MethodGet, "/v1/subscription", "", token))
}

func (e webhookEnv) syncRequest(token, key, body string) *http.Request {
	req := e.send(http.MethodPost, "/v1/subscription/sync", body, token)
	if key != "" {
		req.Header.Set("Idempotency-Key", key)
	}
	return req
}

func (e webhookEnv) syncSubscription(t *testing.T, token, key string) *httptest.ResponseRecorder {
	t.Helper()
	return e.c.ServeOp(t, contracttest.Op("syncSubscription"), e.handler, e.syncRequest(token, key, ""))
}

func decodeStatus(t *testing.T, rec *httptest.ResponseRecorder) gen.SubscriptionStatus {
	t.Helper()
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())
	assert.Equal(t, "no-store", rec.Header().Get("Cache-Control"))
	var status gen.SubscriptionStatus
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &status))
	return status
}

// customerPath is the fake's customer resource, where a queued fault fails a read.
func customerPath(userID string) string {
	return "/v2/projects/" + rcfake.DefaultProjectID + "/customers/" + userID
}

func TestContract_getSubscription(t *testing.T) {
	env := newWebhookEnv(t)
	session := env.signUp(t, "nora.estado@example.com", acceptableSample)
	user := session.User.Id.String()

	t.Run("before any read: the trial, no plan, never synced", func(t *testing.T) {
		rec := env.getSubscription(t, session.Tokens.AccessToken)

		status := decodeStatus(t, rec)
		assert.Equal(t, gen.Trial, status.Access.Access)
		assert.Nil(t, status.Plan)
		assert.Nil(t, status.SyncedAt)
		assert.Contains(t, rec.Body.String(), `"plan":null`)
		assert.Contains(t, rec.Body.String(), `"synced_at":null`)
	})

	t.Run("after a purchase: pro with the stored plan", func(t *testing.T) {
		env.purchase(user)
		require.Equal(t, http.StatusOK, env.deliver(t, webhookBody("evt-status", user, "")).Code)

		status := decodeStatus(t, env.getSubscription(t, session.Tokens.AccessToken))

		assert.Equal(t, gen.Pro, status.Access.Access)
		require.NotNil(t, status.Plan)
		assert.Equal(t, "cc_pro_monthly", status.Plan.ProductId)
		require.NotNil(t, status.Plan.Period)
		assert.Equal(t, gen.Monthly, *status.Plan.Period)
		assert.Equal(t, gen.AppStore, status.Plan.Store)
		assert.Equal(t, gen.Active, status.Plan.State)
		assert.True(t, status.Plan.Sandbox)
		assert.NotNil(t, status.SyncedAt)
	})

	t.Run("another user sees only their own status", func(t *testing.T) {
		other := env.signUp(t, "omar.ajeno@example.com", acceptableSample)
		status := decodeStatus(t, env.getSubscription(t, other.Tokens.AccessToken))
		assert.Equal(t, gen.Trial, status.Access.Access)
		assert.Nil(t, status.Plan)
	})

	t.Run("without a token: 401", func(t *testing.T) {
		rec := env.getSubscription(t, "")
		assert.Equal(t, http.StatusUnauthorized, rec.Code)
	})

	t.Run("module off: hidden (the last subtest: the flag stays off)", func(t *testing.T) {
		env.apply(t, subscriptionsModules, flagtest.Static{"module_auth": true})

		rec := env.getSubscription(t, session.Tokens.AccessToken)
		flagtest.AssertHidden(t, rec)
		rec = env.c.ServeOp(t, contracttest.Op("syncSubscription"), env.handler, env.syncRequest(session.Tokens.AccessToken, "k", ""))
		flagtest.AssertHidden(t, rec)
	})
}

func TestContract_syncSubscription(t *testing.T) {
	env := newWebhookEnv(t)
	session := env.signUp(t, "sara.sync@example.com", acceptableSample)
	user := session.User.Id.String()
	token := session.Tokens.AccessToken

	t.Run("a sync pulls RevenueCat for the caller and answers the new status", func(t *testing.T) {
		env.purchase(user)

		status := decodeStatus(t, env.syncSubscription(t, token, "sync-1"))

		assert.Equal(t, gen.Pro, status.Access.Access)
		require.NotNil(t, status.Plan)
		assert.Equal(t, gen.Active, status.Plan.State)
		_, holds := env.proEndsAt(t, user)
		assert.True(t, holds)
	})

	t.Run("the same key replays the stored status without a RevenueCat read", func(t *testing.T) {
		// A read now would fail: the replay must not make one.
		env.fake.QueueFault(customerPath(user), rcfake.Fault{Status: http.StatusInternalServerError})
		env.fake.QueueFault(customerPath(user), rcfake.Fault{Status: http.StatusInternalServerError})

		status := decodeStatus(t, env.syncSubscription(t, token, "sync-1"))

		assert.Equal(t, gen.Pro, status.Access.Access)

		t.Run("and a new key with RevenueCat down is 503 upstream_unavailable", func(t *testing.T) {
			rec := env.syncSubscription(t, token, "sync-2")

			assert.Equal(t, http.StatusServiceUnavailable, rec.Code, rec.Body.String())
			assert.Contains(t, rec.Body.String(), `"code":"upstream_unavailable"`)
			_, holds := env.proEndsAt(t, user)
			assert.True(t, holds, "a failed read never revokes")
		})
	})

	t.Run("any body is 400 validation_failed", func(t *testing.T) {
		for _, body := range []string{`{}`, `{"app_user_id":"` + user + `"}`} {
			rec := env.c.ServeOp(t, contracttest.Op("syncSubscription"), env.handler, env.syncRequest(token, "sync-body", body))

			assert.Equal(t, http.StatusBadRequest, rec.Code, body)
			assert.Contains(t, rec.Body.String(), `"code":"validation_failed"`)
		}
	})

	t.Run("a missing Idempotency-Key is 400", func(t *testing.T) {
		rec := env.c.ServeOp(t, contracttest.Op("syncSubscription"), env.handler, env.syncRequest(token, "", ""))
		assert.Equal(t, http.StatusBadRequest, rec.Code)
	})

	t.Run("without a token: 401", func(t *testing.T) {
		rec := env.syncSubscription(t, "", "sync-anon")
		assert.Equal(t, http.StatusUnauthorized, rec.Code)
	})
}

// The per-user sync budget (subscription_syncs, 30/hour) answers 429 with
// Retry-After; replays count, so a client cannot loop on one key either.
func TestContract_syncSubscription_userBudget(t *testing.T) {
	env := newWebhookEnv(t)
	session := env.signUp(t, "tito.limite@example.com", acceptableSample)
	token := session.Tokens.AccessToken

	var last *httptest.ResponseRecorder
	for i := range 31 {
		last = env.do(env.syncRequest(token, "budget-key", ""))
		if last.Code == http.StatusTooManyRequests {
			assert.Equal(t, 30, i, "the 31st sync of the hour is refused")
			break
		}
		require.Equal(t, http.StatusOK, last.Code, strconv.Itoa(i)+": "+last.Body.String())
	}
	rec := env.c.ServeOp(t, contracttest.Op("syncSubscription"), env.handler, env.syncRequest(token, "budget-key", ""))
	require.Equal(t, http.StatusTooManyRequests, rec.Code)
	wait, err := strconv.Atoi(rec.Header().Get("Retry-After"))
	require.NoError(t, err)
	assert.Positive(t, wait)
	assert.True(t, strings.Contains(rec.Body.String(), `"code":"rate_limited"`))

	other := env.signUp(t, "uma.libre@example.com", acceptableSample)
	assert.Equal(t, http.StatusOK, env.do(env.syncRequest(other.Tokens.AccessToken, "budget-key", "")).Code, "the budget is per user")
}

// TestContract_syncSubscription_sameKeyOnce: one key is one RevenueCat pull, whether
// the user has a mirror row or not, and however many requests carry it at once
// (code review M7-4 m1).
func TestContract_syncSubscription_sameKeyOnce(t *testing.T) {
	env := newWebhookEnv(t)

	t.Run("a user RevenueCat has never seen replays the same key", func(t *testing.T) {
		session := env.signUp(t, "nadia.nueva@example.com", acceptableSample)
		user := session.User.Id.String()
		token := session.Tokens.AccessToken
		require.Equal(t, http.StatusOK, env.syncSubscription(t, token, "first-key").Code)

		for range 4 {
			env.fake.QueueFault(customerPath(user), rcfake.Fault{Status: http.StatusInternalServerError})
		}
		rec := env.syncSubscription(t, token, "first-key")

		assert.Equal(t, http.StatusOK, rec.Code, "a replay makes no read: %s", rec.Body.String())
	})

	t.Run("concurrent requests with one key make one pull", func(t *testing.T) {
		session := env.signUp(t, "carla.carrera@example.com", acceptableSample)
		user := session.User.Id.String()
		token := session.Tokens.AccessToken
		env.purchase(user)
		// The first read is slow; every later one fails. A second pull would be a 503.
		env.fake.QueueFault(customerPath(user), rcfake.Fault{Delay: 400 * time.Millisecond})
		for range 4 {
			env.fake.QueueFault(customerPath(user), rcfake.Fault{Status: http.StatusInternalServerError})
		}

		codes := make(chan int, 2)
		var wg sync.WaitGroup
		for range 2 {
			wg.Go(func() { codes <- env.do(env.syncRequest(token, "same-key", "")).Code })
		}
		wg.Wait()
		close(codes)

		for code := range codes {
			assert.Equal(t, http.StatusOK, code)
		}
	})
}

// TestContract_syncSubscription_moreUsersThanThePool: syncs of more users than the
// cc_webhook pool holds, each read slow, all complete: no sync holds a connection
// across its RevenueCat read (code review M7-4 N1).
func TestContract_syncSubscription_moreUsersThanThePool(t *testing.T) {
	env := newWebhookEnv(t)
	const users = 25
	tokens := make([]string, users)
	for i := range users {
		session := env.signUpFrom(t, fmt.Sprintf("203.0.113.%d:1234", 100+i), fmt.Sprintf("pool.%02d@example.com", i))
		tokens[i] = session.Tokens.AccessToken
		user := session.User.Id.String()
		env.purchase(user)
		env.fake.QueueFault(customerPath(user), rcfake.Fault{Delay: 300 * time.Millisecond})
	}

	codes := make(chan int, users)
	done := make(chan struct{})
	go func() {
		var wg sync.WaitGroup
		for _, token := range tokens {
			wg.Go(func() { codes <- env.do(env.syncRequest(token, "pool-key", "")).Code })
		}
		wg.Wait()
		close(done)
	}()
	select {
	case <-done:
	case <-time.After(30 * time.Second):
		t.Fatal("syncs of more users than the pool holds did not complete")
	}
	close(codes)
	for code := range codes {
		assert.Equal(t, http.StatusOK, code)
	}
}

// signUpFrom is signUp from its own client address, past the per-address sign-up limit.
func (e webhookEnv) signUpFrom(t *testing.T, addr, email string) gen.AuthSession {
	t.Helper()
	from := func(req *http.Request) *http.Request { req.RemoteAddr = addr; return req }
	rec := e.do(from(e.post("/v1/auth/register", registerJSON(email, "v1"))))
	require.Equal(t, http.StatusAccepted, rec.Code, rec.Body.String())
	rec = e.do(from(e.post("/v1/auth/verify-email", verifyJSON(email, e.lastCode(t), acceptableSample))))
	require.Equal(t, http.StatusCreated, rec.Code, rec.Body.String())
	var session gen.AuthSession
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &session))
	return session
}
