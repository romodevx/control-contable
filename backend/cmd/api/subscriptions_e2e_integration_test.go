//go:build integration

package main

import (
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
	subscriptionscore "github.com/romodevx/control-contable/backend/cmd/internal/subscriptions"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
	"github.com/romodevx/control-contable/backend/internal/platform/flags"
	"github.com/romodevx/control-contable/backend/internal/platform/flags/flagsgorm"
	"github.com/romodevx/control-contable/backend/internal/platform/flags/flagtest"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/rcfake"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/store"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/usecase"
)

// M7-7.1: the subscription lifecycle end to end. The real API composition root (cc_app
// and cc_webhook over Postgres), the worker's reconcile job wired as cmd/worker wires
// it, and the dev RevenueCat fake behind httptest. RevenueCat's real API is never
// called and every secret is generated at run time. The app side (Planes, purchase,
// restore) is covered by the widget tests over the fake gateway; the store-sandbox
// device matrix is M7-7.3 (owner-gated).

var e2eModules = []string{"module_auth", "module_subscriptions", "module_taxpayers", "module_incomes"}

// e2eProduct is the monthly plan every scenario buys.
const e2eProduct = "cc_pro_monthly"

type e2eUser struct {
	id, token string
}

// e2e is the lifecycle fixture: one database, one fake, one API, one reconcile job.
type e2e struct {
	webhookEnv
	seq int
}

func newE2E(t *testing.T) *e2e {
	t.Helper()
	env := &e2e{webhookEnv: newWebhookEnv(t)}
	env.apply(t, e2eModules, allOn(e2eModules))
	return env
}

// newUser signs a user up from its own client address (past the sign-up limit).
func (e *e2e) newUser(t *testing.T) e2eUser {
	t.Helper()
	e.seq++
	session := e.signUpFrom(t, fmt.Sprintf("198.51.100.%d:4000", e.seq), fmt.Sprintf("e2e.user%02d@example.com", e.seq))
	return e2eUser{id: session.User.Id.String(), token: session.Tokens.AccessToken}
}

// subscription is one active sandbox monthly subscription of userID ending in d.
func subscription(userID, id string, d time.Duration) rcfake.FakeSubscription {
	ends := time.Now().Add(d)
	return rcfake.FakeSubscription{
		ID: id, OriginalCustomerID: userID, ProductID: e2eProduct, EntitlementLookupKey: "pro",
		Store: "app_store", Environment: "sandbox", Status: "active", GivesAccess: true, EndsAt: &ends, WillRenew: true,
	}
}

// setRC replaces the RevenueCat customer userID with these subscriptions.
func (e *e2e) setRC(userID string, subs ...rcfake.FakeSubscription) {
	e.fake.SetCustomer(rcfake.Customer{ID: userID, Aliases: []string{userID}, Subscriptions: subs})
}

// emit is a signed webhook delivery of type for the user, stamped at.
func (e *e2e) emit(t *testing.T, eventType, id, userID string, at time.Time, moreAliases ...string) *httptest.ResponseRecorder {
	t.Helper()
	aliases := `"` + strings.Join(append([]string{userID}, moreAliases...), `","`) + `"`
	body := `{"api_version":"1.0","event":{"id":"` + id + `","type":"` + eventType + `","app_user_id":"` + userID +
		`","aliases":[` + aliases + `],"environment":"SANDBOX","event_timestamp_ms":` +
		strconv.FormatInt(at.UnixMilli(), 10) + `,"product_id":"` + e2eProduct + `"}}`
	return e.deliver(t, body)
}

func (e *e2e) status(t *testing.T, u e2eUser) gen.SubscriptionStatus {
	t.Helper()
	return decodeStatus(t, e.getSubscription(t, u.token))
}

func (e *e2e) access(t *testing.T, u e2eUser) gen.AccessLevel { return e.status(t, u).Access.Access }

func (e *e2e) holdsPro(t *testing.T, u e2eUser) bool {
	t.Helper()
	_, holds := e.proEndsAt(t, u.id)
	return holds
}

// reconcile runs the worker's subscriptions_reconcile job once, wired as cmd/worker
// wires it: ids from the cc_worker definers, reads on the shared budget through
// cc_worker, writes through cc_webhook. The flag service is fresh, so the run sees
// the flags as they are now.
func (e *e2e) reconcile(t *testing.T) {
	t.Helper()
	workerDB := e.pg.Connect(t, pgtest.RoleWorker)
	units, err := pgdb.NewTxManager(workerDB)
	require.NoError(t, err)
	webhookUnits, err := pgdb.NewTxManager(e.webhook)
	require.NoError(t, err)
	core, err := subscriptionscore.New(subscriptionscore.Deps{
		Env: config.EnvDev, Cfg: e.cfg, BudgetPool: workerDB, Units: webhookUnits, Now: time.Now, Logger: e.logger,
	})
	require.NoError(t, err)
	g, err := flagsgorm.Open(workerDB)
	require.NoError(t, err)
	job, err := usecase.NewReconcileJob(usecase.ReconcileDeps{
		Ingestor: core.Ingestor, Syncer: core.Syncer, System: units, Candidates: store.NewWorker(),
		Flags: flags.NewService(flagsgorm.NewReader(g)), Hasher: core.Hasher, Now: time.Now, Logger: e.logger,
	})
	require.NoError(t, err)
	require.NoError(t, job.Run(t.Context()))
}

// makeDue makes a failed event's retry due now (the backoff is 1 minute at least).
func (e *e2e) makeDue(t *testing.T, eventID string) {
	t.Helper()
	res, err := e.webhook.ExecContext(t.Context(),
		`UPDATE revenuecat_events SET next_attempt_at = now() - interval '1 second' WHERE event_id = $1 AND processed_at IS NULL`, eventID)
	require.NoError(t, err)
	n, err := res.RowsAffected()
	require.NoError(t, err)
	require.EqualValues(t, 1, n, "the pending event %s", eventID)
}

func (e *e2e) inboxRows(t *testing.T, eventID string) int {
	t.Helper()
	var n int
	require.NoError(t, e.webhook.QueryRowContext(t.Context(),
		`SELECT count(*) FROM revenuecat_events WHERE event_id = $1`, eventID).Scan(&n))
	return n
}

// readOnlyWithTaxpayer makes u a taxpayer to create incomes on, then ends the trial: the
// create gate is then the subscription alone.
func (e *e2e) readOnlyWithTaxpayer(t *testing.T, u e2eUser, taxpayerID, rfc string) {
	t.Helper()
	e.createIncomeTaxpayer(t, e.c, u.token, taxpayerID, "fisica", rfc, `{"regime_code":"612","start_period":"2026-01"}`)
	e.makeReadOnly(t, u.id)
}

func (e *e2e) createIncome(t *testing.T, u e2eUser, taxpayerID string, n int) *httptest.ResponseRecorder {
	t.Helper()
	return e.c.ServeOp(t, contracttest.Op("createIncome"), e.handler, e.send(http.MethodPost, incomesPath(taxpayerID),
		incomeJSON(t, clientIncomeID(n), map[string]any{"collected_on": fmt.Sprintf("2026-09-%02d", 10+n)}), u.token))
}

func TestE2E_subscriptionLifecycle(t *testing.T) {
	env := newE2E(t)

	t.Run("purchase, sync, pro: a read-only user buys and can create again (M7-AC1)", func(t *testing.T) {
		u := env.newUser(t)
		env.readOnlyWithTaxpayer(t, u, incomeTaxpayerA, rfcAna)
		require.Equal(t, http.StatusPaymentRequired, env.createIncome(t, u, incomeTaxpayerA, 1).Code, "read-only before buying")
		require.Equal(t, gen.ReadOnly, env.access(t, u))

		env.setRC(u.id, subscription(u.id, "sub_purchase", 2*time.Hour))
		status := decodeStatus(t, env.syncSubscription(t, u.token, "purchase-1"))

		assert.Equal(t, gen.Pro, status.Access.Access)
		require.NotNil(t, status.Plan)
		assert.Equal(t, gen.Active, status.Plan.State)
		assert.Equal(t, gen.Pro, env.access(t, u), "GET reads the same truth")
		rec := env.createIncome(t, u, incomeTaxpayerA, 1)
		assert.Equal(t, http.StatusCreated, rec.Code, "creates are no longer 402: %s", rec.Body.String())
	})

	t.Run("renewal: the new period moves the access end (and the webhook is idempotent)", func(t *testing.T) {
		u := env.newUser(t)
		env.setRC(u.id, subscription(u.id, "sub_renew", 2*time.Hour))
		require.Equal(t, http.StatusOK, env.emit(t, "INITIAL_PURCHASE", "e2e-renew-1", u.id, time.Now()).Code)
		before, holds := env.proEndsAt(t, u.id)
		require.True(t, holds)

		env.setRC(u.id, subscription(u.id, "sub_renew", 10*time.Hour))
		require.Equal(t, http.StatusOK, env.emit(t, "RENEWAL", "e2e-renew-2", u.id, time.Now()).Code)

		after, _ := env.proEndsAt(t, u.id)
		assert.Greater(t, after.Sub(before), 7*time.Hour, "ends_at followed RevenueCat's new period")
		assert.Equal(t, gen.Pro, env.access(t, u))
	})

	t.Run("cancel: auto-renew off keeps pro until the period ends, then expiry revokes", func(t *testing.T) {
		u := env.newUser(t)
		sub := subscription(u.id, "sub_cancel", 3*time.Hour)
		env.setRC(u.id, sub)
		require.Equal(t, http.StatusOK, env.emit(t, "INITIAL_PURCHASE", "e2e-cancel-1", u.id, time.Now()).Code)

		sub.WillRenew = false
		env.setRC(u.id, sub)
		require.Equal(t, http.StatusOK, env.emit(t, "CANCELLATION", "e2e-cancel-2", u.id, time.Now()).Code)
		status := env.status(t, u)
		assert.Equal(t, gen.Pro, status.Access.Access, "cancelled but paid up")
		require.NotNil(t, status.Plan)
		assert.False(t, status.Plan.WillRenew)

		past := time.Now().Add(-time.Minute)
		sub.Status, sub.GivesAccess, sub.EndsAt = "expired", false, &past
		env.setRC(u.id, sub)
		require.Equal(t, http.StatusOK, env.emit(t, "EXPIRATION", "e2e-cancel-3", u.id, time.Now()).Code)
		assert.False(t, env.holdsPro(t, u))
		assert.NotEqual(t, gen.Pro, env.access(t, u))
	})

	t.Run("refund: pro is removed, creates are 402, reads and deletes still work (M7-AC2)", func(t *testing.T) {
		u := env.newUser(t)
		env.readOnlyWithTaxpayer(t, u, incomeTaxpayerB, rfcOther)
		sub := subscription(u.id, "sub_refund", 5*time.Hour)
		env.setRC(u.id, sub)
		require.Equal(t, http.StatusOK, env.emit(t, "INITIAL_PURCHASE", "e2e-refund-1", u.id, time.Now()).Code)
		require.Equal(t, http.StatusCreated, env.createIncome(t, u, incomeTaxpayerB, 2).Code)

		now := time.Now()
		sub.Status, sub.GivesAccess, sub.EndsAt, sub.WillRenew = "expired", false, &now, false
		env.setRC(u.id, sub)
		require.Equal(t, http.StatusOK, env.emit(t, "CANCELLATION", "e2e-refund-2", u.id, time.Now()).Code)

		assert.False(t, env.holdsPro(t, u))
		assert.Equal(t, gen.ReadOnly, env.access(t, u))
		rec := env.createIncome(t, u, incomeTaxpayerB, 3)
		require.Equal(t, http.StatusPaymentRequired, rec.Code, rec.Body.String())
		assert.Equal(t, gen.ErrorCodeEntitlementRequired, decodeError(t, rec).Error.Code)
		target := incomesPath(incomeTaxpayerB, "/", clientIncomeID(2))
		rec = env.c.ServeOp(t, contracttest.Op("getIncome"), env.handler, env.send(http.MethodGet, target, "", u.token))
		assert.Equal(t, http.StatusOK, rec.Code, "reads still work")
		rec = env.c.ServeOp(t, contracttest.Op("deleteIncome"), env.handler, env.send(http.MethodDelete, target, "", u.token))
		assert.Equal(t, http.StatusNoContent, rec.Code, "deletes still work")
	})

	t.Run("refund with no webhook: the daily sweep removes pro (M7-AC5c)", func(t *testing.T) {
		u := env.newUser(t)
		sub := subscription(u.id, "sub_lost", 5*time.Hour)
		env.setRC(u.id, sub)
		require.Equal(t, gen.Pro, decodeStatus(t, env.syncSubscription(t, u.token, "lost-1")).Access.Access)

		now := time.Now()
		sub.Status, sub.GivesAccess, sub.EndsAt = "expired", false, &now
		env.setRC(u.id, sub) // RevenueCat refunded; no delivery ever arrives
		require.True(t, env.holdsPro(t, u), "nothing told us yet")
		logsBefore := len(env.logs.String())

		// The sweep re-reads ceil(active/288) holders per 5-minute run, stalest first, so
		// every holder is read within a day; here a run is one read and the other
		// scenarios' holders are ahead of this one, so at most `active` runs reach it.
		for run := 0; run < 10 && env.holdsPro(t, u); run++ {
			env.reconcile(t)
		}

		assert.False(t, env.holdsPro(t, u), "the sweep caught it")
		assert.NotEqual(t, gen.Pro, env.access(t, u))
		logs := env.logs.String()[logsBefore:]
		assert.Contains(t, logs, `"event":"subscriptions_sweep_mismatch"`, "a lost revocation is an alertable event")
		assert.Contains(t, logs, `"reason":"pro_revoked"`)
		assert.NotContains(t, logs, u.id, "the alert carries a keyed hash, never the id")
	})

	t.Run("refund in billing grace with no webhook: the daily sweep removes pro (security review M7 L1)", func(t *testing.T) {
		u := env.newUser(t)
		sub := subscription(u.id, "sub_grace_lost", time.Hour)
		env.setRC(u.id, sub)
		require.Equal(t, http.StatusOK, env.emit(t, "INITIAL_PURCHASE", "e2e-grace-lost-1", u.id, time.Now()).Code)

		// The grace deadline is days away: past the near-expiry horizon, so only the
		// sweep re-reads this holder.
		ended, deadline := time.Now().Add(-time.Hour), time.Now().Add(10*24*time.Hour)
		sub.Status, sub.EndsAt, sub.AccessExpiresAt = "in_grace_period", &ended, &deadline
		env.setRC(u.id, sub)
		require.Equal(t, http.StatusOK, env.emit(t, "BILLING_ISSUE", "e2e-grace-lost-2", u.id, time.Now()).Code)
		require.Equal(t, gen.GracePeriod, env.status(t, u).Plan.State)

		now := time.Now()
		sub.Status, sub.GivesAccess, sub.EndsAt, sub.AccessExpiresAt = "expired", false, &now, nil
		env.setRC(u.id, sub) // RevenueCat refunded; no delivery ever arrives
		require.True(t, env.holdsPro(t, u), "nothing told us yet")

		for run := 0; run < 10 && env.holdsPro(t, u); run++ {
			env.reconcile(t)
		}

		assert.False(t, env.holdsPro(t, u), "the sweep reads grace holders too")
		assert.NotEqual(t, gen.Pro, env.access(t, u))
	})

	t.Run("billing grace: pro until RevenueCat's deadline, shown as grace_period (M7-AC3)", func(t *testing.T) {
		u := env.newUser(t)
		sub := subscription(u.id, "sub_grace", time.Hour)
		env.setRC(u.id, sub)
		require.Equal(t, http.StatusOK, env.emit(t, "INITIAL_PURCHASE", "e2e-grace-1", u.id, time.Now()).Code)

		ended, deadline := time.Now().Add(-time.Hour), time.Now().Add(4*time.Hour)
		sub.Status, sub.EndsAt, sub.AccessExpiresAt = "in_grace_period", &ended, &deadline
		env.setRC(u.id, sub)
		require.Equal(t, http.StatusOK, env.emit(t, "BILLING_ISSUE", "e2e-grace-2", u.id, time.Now()).Code)

		status := env.status(t, u)
		assert.Equal(t, gen.Pro, status.Access.Access)
		require.NotNil(t, status.Plan)
		assert.Equal(t, gen.GracePeriod, status.Plan.State)
		ends, holds := env.proEndsAt(t, u.id)
		require.True(t, holds)
		assert.WithinDuration(t, deadline, ends, time.Minute, "access ends at the grace deadline")
	})

	t.Run("billing retry: RevenueCat stops giving access and pro goes, shown as billing_retry", func(t *testing.T) {
		u := env.newUser(t)
		sub := subscription(u.id, "sub_retry", time.Hour)
		env.setRC(u.id, sub)
		require.Equal(t, http.StatusOK, env.emit(t, "INITIAL_PURCHASE", "e2e-retry-1", u.id, time.Now()).Code)

		retryUntil := time.Now().Add(time.Hour)
		sub.Status, sub.GivesAccess, sub.EndsAt = "in_billing_retry", false, &retryUntil
		env.setRC(u.id, sub)
		require.Equal(t, http.StatusOK, env.emit(t, "BILLING_ISSUE", "e2e-retry-2", u.id, time.Now()).Code)

		assert.False(t, env.holdsPro(t, u))
		status := env.status(t, u)
		assert.NotEqual(t, gen.Pro, status.Access.Access)
		require.NotNil(t, status.Plan)
		assert.Equal(t, gen.BillingRetry, status.Plan.State)
	})

	t.Run("transfer: the source loses pro before the destination gains it, never both (M7-AC5b)", func(t *testing.T) {
		src, dst := env.newUser(t), env.newUser(t)
		env.setRC(src.id, subscription(src.id, "sub_moved", 5*time.Hour))
		require.Equal(t, http.StatusOK, env.emit(t, "INITIAL_PURCHASE", "e2e-transfer-1", src.id, time.Now()).Code)
		require.True(t, env.holdsPro(t, src))

		env.fake.SetCustomer(rcfake.Customer{ID: dst.id, Aliases: []string{dst.id}})
		env.fake.Transfer(src.id, dst.id)
		body := transferBody("e2e-transfer-2", src.id, dst.id)
		require.Equal(t, http.StatusOK, env.deliver(t, body).Code)

		assert.False(t, env.holdsPro(t, src), "the source lost pro")
		assert.True(t, env.holdsPro(t, dst), "the destination gained it")
		audit := env.proAudit(t, src.id, dst.id)
		assert.Equal(t, []string{src.id + "/revoked", dst.id + "/granted"}, audit[len(audit)-2:], "revoked first")
	})

	t.Run("alias merge across two of our users: conflict_multi_user grants none", func(t *testing.T) {
		a, b := env.newUser(t), env.newUser(t)
		env.fake.SetCustomer(rcfake.Customer{ID: a.id, Aliases: []string{a.id, b.id},
			Subscriptions: []rcfake.FakeSubscription{subscription(a.id, "sub_merged", 5*time.Hour)}})
		logsBefore := len(env.logs.String())

		// The event names one user; RevenueCat's read finds both ids on the customer.
		require.Equal(t, http.StatusOK, env.emit(t, "INITIAL_PURCHASE", "e2e-merge-1", a.id, time.Now()).Code)
		// A delivery that itself names both users is the event-level conflict.
		require.Equal(t, http.StatusOK, env.emit(t, "INITIAL_PURCHASE", "e2e-merge-2", a.id, time.Now(), b.id).Code)

		assert.Equal(t, "conflict_multi_user", env.event(t, "e2e-merge-2").outcome)
		assert.False(t, env.holdsPro(t, a))
		assert.False(t, env.holdsPro(t, b))
		assert.NotEqual(t, gen.Pro, env.access(t, a))
		assert.NotEqual(t, gen.Pro, env.access(t, b))
		assert.Contains(t, env.logs.String()[logsBefore:], "subscription_alias_conflict", "the alert fires")
	})

	t.Run("duplicate and out-of-order deliveries leave RevenueCat's latest truth (M7-AC4)", func(t *testing.T) {
		u := env.newUser(t)
		sub := subscription(u.id, "sub_order", 5*time.Hour)
		env.setRC(u.id, sub)
		require.Equal(t, http.StatusOK, env.emit(t, "INITIAL_PURCHASE", "e2e-order-1", u.id, time.Now()).Code)
		var wg sync.WaitGroup
		for range 6 {
			wg.Go(func() {
				assert.Equal(t, http.StatusOK, env.emit(t, "INITIAL_PURCHASE", "e2e-order-1", u.id, time.Now()).Code)
			})
		}
		wg.Wait()
		assert.Equal(t, 1, env.inboxRows(t, "e2e-order-1"), "one row however many deliveries")

		now := time.Now()
		sub.Status, sub.GivesAccess, sub.EndsAt = "expired", false, &now
		env.setRC(u.id, sub)
		require.Equal(t, http.StatusOK, env.emit(t, "EXPIRATION", "e2e-order-2", u.id, time.Now()).Code)
		require.False(t, env.holdsPro(t, u))

		// The purchase event arrives again, late and from before the expiry: it is
		// stale, and must not bring pro back.
		stale := env.emit(t, "INITIAL_PURCHASE", "e2e-order-0", u.id, time.Now().Add(-time.Hour))
		require.Equal(t, http.StatusOK, stale.Code)
		assert.Equal(t, "superseded", env.event(t, "e2e-order-0").outcome)
		assert.False(t, env.holdsPro(t, u), "the stored state is RevenueCat's latest read")
	})

	t.Run("RevenueCat down: the webhook answers 200, the worker applies it later (M7-AC6)", func(t *testing.T) {
		u := env.newUser(t)
		env.setRC(u.id, subscription(u.id, "sub_down", 5*time.Hour))
		for range 2 { // one read, two attempts
			env.fake.QueueFault(customerPath(u.id), rcfake.Fault{Status: http.StatusServiceUnavailable})
		}

		require.Equal(t, http.StatusOK, env.emit(t, "INITIAL_PURCHASE", "e2e-down-1", u.id, time.Now()).Code)

		assert.Equal(t, "failed_upstream", env.event(t, "e2e-down-1").outcome)
		assert.False(t, env.holdsPro(t, u), "nothing applied yet")
		env.makeDue(t, "e2e-down-1")
		env.reconcile(t)
		assert.Equal(t, "processed", env.event(t, "e2e-down-1").outcome)
		assert.True(t, env.holdsPro(t, u), "RevenueCat is back: the retry applied it")
	})

	t.Run("RevenueCat down: a sync is 503 and existing pro is untouched (M7-AC6)", func(t *testing.T) {
		u := env.newUser(t)
		env.setRC(u.id, subscription(u.id, "sub_down2", 5*time.Hour))
		require.Equal(t, gen.Pro, decodeStatus(t, env.syncSubscription(t, u.token, "down2-1")).Access.Access)
		for range 2 {
			env.fake.QueueFault(customerPath(u.id), rcfake.Fault{Status: http.StatusInternalServerError})
		}

		rec := env.syncSubscription(t, u.token, "down2-2")

		assert.Equal(t, http.StatusServiceUnavailable, rec.Code, rec.Body.String())
		assert.Equal(t, gen.Pro, env.access(t, u), "GET keeps the last known truth")
	})

	t.Run("RevenueCat 429 storm: syncs are 503, the breaker stays closed, the next read works", func(t *testing.T) {
		u := env.newUser(t)
		env.setRC(u.id, subscription(u.id, "sub_storm", 5*time.Hour))
		logsBefore := len(env.logs.String())
		const storm = 8 // past the breaker's threshold of 5 consecutive failures
		for i := range storm {
			env.fake.QueueFault(customerPath(u.id), rcfake.Fault{Status: http.StatusTooManyRequests, RetryAfter: "30"})
			rec := env.syncSubscription(t, u.token, "storm-"+strconv.Itoa(i))
			require.Equal(t, http.StatusServiceUnavailable, rec.Code, rec.Body.String())
		}

		rec := env.syncSubscription(t, u.token, "storm-after")

		assert.Equal(t, gen.Pro, decodeStatus(t, rec).Access.Access, "not short-circuited: the breaker never opened")
		assert.NotContains(t, env.logs.String()[logsBefore:], `"state":"open"`, "429 is back-pressure, not a failure")
	})

	t.Run("a short Retry-After is honored once, then the read succeeds", func(t *testing.T) {
		u := env.newUser(t)
		env.setRC(u.id, subscription(u.id, "sub_wait", 5*time.Hour))
		env.fake.QueueFault(customerPath(u.id), rcfake.Fault{Status: http.StatusTooManyRequests, RetryAfter: "1"})

		assert.Equal(t, gen.Pro, decodeStatus(t, env.syncSubscription(t, u.token, "wait-1")).Access.Access)
	})

	t.Run("flag OFF: the operations are hidden, a held pro keeps working, and ON again catches up (M7-AC7)", func(t *testing.T) {
		u := env.newUser(t)
		sub := subscription(u.id, "sub_flag", 5*time.Hour)
		env.setRC(u.id, sub)
		require.Equal(t, gen.Pro, decodeStatus(t, env.syncSubscription(t, u.token, "flag-1")).Access.Access)

		flagtest.OnOff(t, "module_subscriptions", func(t *testing.T, f flagtest.Static, on bool) {
			for _, m := range []string{"module_auth", "module_taxpayers", "module_incomes"} {
				f[m] = true
			}
			env.apply(t, e2eModules, f)
			if on {
				return
			}
			flagtest.AssertHidden(t, env.c.ServeOp(t, contracttest.Op("getSubscription"), env.handler, env.send(http.MethodGet, "/v1/subscription", "", u.token)))
			flagtest.AssertHidden(t, env.c.ServeOp(t, contracttest.Op("syncSubscription"), env.handler, env.syncRequest(u.token, "flag-2", "")))
			flagtest.AssertHidden(t, env.emit(t, "EXPIRATION", "e2e-flag-off", u.id, time.Now()))
			assert.True(t, env.holdsPro(t, u), "existing pro rows keep working while OFF")
			assert.Equal(t, 0, env.inboxRows(t, "e2e-flag-off"), "nothing is stored while OFF")
			env.grantComp(t, env.newUser(t).id) // comp grants never needed the module

			// RevenueCat refunds while the module is OFF; the delivery was refused.
			now := time.Now()
			sub.Status, sub.GivesAccess, sub.EndsAt = "expired", false, &now
			env.setRC(u.id, sub)
		})
		env.apply(t, e2eModules, allOn(e2eModules))
		env.reconcile(t)

		assert.False(t, env.holdsPro(t, u), "the re-enable pass re-read every non-none row")
		assert.NotEqual(t, gen.Pro, env.access(t, u))
	})
}

// TestE2E_demoMonetizationPreset is the preset smoke (M7-7.1): applying
// demo_monetization turns the subscription module ON with the modules it needs and the
// whole lifecycle answers; demo_core (no subscriptions) hides it.
func TestE2E_demoMonetizationPreset(t *testing.T) {
	env := newE2E(t)
	u := env.newUser(t)
	env.setRC(u.id, subscription(u.id, "sub_preset", 5*time.Hour))
	getStatus := func() *httptest.ResponseRecorder { return env.getSubscription(t, u.token) }
	syncStatus := func(key string) *httptest.ResponseRecorder { return env.syncSubscription(t, u.token, key) }

	_, err := env.store.ApplyPreset(t.Context(), "demo_core")
	require.NoError(t, err)
	env.flags.Invalidate()
	assert.NotContains(t, env.enabledFlags(t), "module_subscriptions")
	flagtest.AssertHidden(t, getStatus())
	flagtest.AssertHidden(t, syncStatus("preset-0"))

	_, err = env.store.ApplyPreset(t.Context(), "demo_monetization")
	require.NoError(t, err)
	env.flags.Invalidate()
	assert.Contains(t, env.enabledFlags(t), "module_subscriptions")
	assert.Equal(t, gen.Trial, decodeStatus(t, getStatus()).Access.Access)
	rec := syncStatus("preset-1")
	assert.Equal(t, gen.Pro, decodeStatus(t, rec).Access.Access, "the purchase flow works under the preset")
}
