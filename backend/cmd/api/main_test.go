package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/adapter/http/contracttest"
	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	"github.com/romodevx/control-contable/backend/adapter/http/health"
	"github.com/romodevx/control-contable/backend/adapter/http/middleware"
	aiassisthttp "github.com/romodevx/control-contable/backend/internal/aiassist/adapter/http"
	aiassistusecase "github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	authhttp "github.com/romodevx/control-contable/backend/internal/auth/adapter/http"
	"github.com/romodevx/control-contable/backend/internal/auth/usecase"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/probe"
	"github.com/romodevx/control-contable/backend/internal/platform/access"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
	"github.com/romodevx/control-contable/backend/internal/platform/crypto"
	"github.com/romodevx/control-contable/backend/internal/platform/flags"
	"github.com/romodevx/control-contable/backend/internal/platform/flags/flagtest"
	"github.com/romodevx/control-contable/backend/internal/platform/logging"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	subscriptionshttp "github.com/romodevx/control-contable/backend/internal/subscriptions/adapter/http"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/adapter/http/webhookauth"
)

var _ gen.StrictServerInterface = api{}

func testConfig() config.Config {
	return config.Config{
		Env:            config.EnvDev,
		HTTPAddr:       "127.0.0.1:0",
		RateLimit:      config.RateLimit{PerSecond: 1, Burst: 3},
		RequestTimeout: 10 * time.Second,
		// The documented defaults (MODULE-aiassist §2.4), as LoadAI would set them.
		AI: config.AI{ConsentVersion: "2026-12-v2", ExtractModel: "claude-haiku-5-5", EscalationModel: "claude-sonnet-5-5", Prices: config.DefaultAIPrices(), TrialScanLimit: 10, TrialAdviceLimit: 10, PaidScanLimit: 300, PaidAdviceLimit: 300,
			TrialDailyCallLimit: 30, PaidDailyCallLimit: 100, MaxInflightPerUser: 2, PerMinuteCallLimit: 6,
			CircuitFailureThreshold: 5, CircuitCooldown: time.Minute,
			UserDailyCostCapMicroUSD: 500000, GlobalDailyCostCapMicroUSD: 20000000},
	}
}

// stubAuth is an auth use case that must not be reached by the platform
// tests; contract and integration tests wire the real ones.
type stubAuth struct{}

func (stubAuth) Execute(context.Context, usecase.RegisterInput) error {
	return errors.New("stub: not wired")
}

type stubVerify struct{}

func (stubVerify) Execute(context.Context, usecase.VerifyInput) (usecase.Session, error) {
	return usecase.Session{}, errors.New("stub: not wired")
}

type stubResend struct{}

func (stubResend) Execute(context.Context, string) error { return errors.New("stub: not wired") }

type stubLogin struct{}

func (stubLogin) Execute(context.Context, usecase.LoginInput) (usecase.Session, error) {
	return usecase.Session{}, errors.New("stub: not wired")
}

// stubAuthModule has stub use cases and the real authenticator over the
// fixture keys, so a secured operation is never reachable unauthenticated.
func stubAuthModule(t *testing.T) authModule {
	t.Helper()
	authn, err := newAuthenticator(testAuthKeys(), time.Now, nil)
	require.NoError(t, err)
	return authModule{
		handler: authhttp.NewHandler(authhttp.UseCases{Register: stubAuth{}, Verify: stubVerify{}, Resend: stubResend{}, Login: stubLogin{}}),
		authn:   authn,
	}
}

func newTestHandler(t *testing.T, cfg config.Config, db health.Pinger) http.Handler {
	t.Helper()
	return newFlaggedHandler(t, cfg, db, flagtest.Static{})
}

func newFlaggedHandler(t *testing.T, cfg config.Config, db health.Pinger, f flagService) http.Handler {
	t.Helper()
	return newHandlerWith(t, cfg, db, f, stubAuthModule(t), logging.New(io.Discard, nil))
}

func newHandlerWith(t *testing.T, cfg config.Config, db health.Pinger, f flagService, auth authModule, logger *slog.Logger) http.Handler {
	t.Helper()
	return newHandlerWithModules(t, cfg, db, f, auth, stubTaxpayersModule(), logger)
}

func newHandlerWithModules(t *testing.T, cfg config.Config, db health.Pinger, f flagService, auth authModule,
	taxpayers taxpayersModule, logger *slog.Logger) http.Handler {
	t.Helper()
	return newHandlerWithAll(t, cfg, db, f, auth, recordModules{
		taxpayers: taxpayers, incomes: stubIncomesModule(), expenses: stubExpensesModule(),
	}, stubTaxEngineModule(), logger)
}

func newHandlerWithAll(t *testing.T, cfg config.Config, db health.Pinger, f flagService, auth authModule,
	records recordModules, taxEngine taxEngineModule, logger *slog.Logger, readers ...aiassistusecase.DocumentReader) http.Handler {
	t.Helper()
	return newHandlerWithSubscriptions(t, cfg, db, f, auth, records, taxEngine, logger, stubSubscriptionsModule(t), readers...)
}

// stubSubscriptionsModule serves the webhook behind a real authenticator keyed with a
// secret nobody knows, over a stub ingestor: routed past the flag gate, never stored.
func stubSubscriptionsModule(t *testing.T) subscriptionsModule {
	t.Helper()
	authn, err := webhookauth.New(webhookauth.Config{
		Bearer: []byte(rand.Text()), RequireSignature: false, MaxBodyBytes: subscriptionshttp.WebhookBodyLimit,
	})
	require.NoError(t, err)
	return newWebhookModule(authn, unconfiguredIngestor{}, subscriptionshttp.NewStatusHandler(unconfiguredStatus{}, unconfiguredStatus{}), nil)
}

func newHandlerWithSubscriptions(t *testing.T, cfg config.Config, db health.Pinger, f flagService, auth authModule,
	records recordModules, taxEngine taxEngineModule, logger *slog.Logger, subscriptions subscriptionsModule,
	readers ...aiassistusecase.DocumentReader) http.Handler {
	t.Helper()
	dashboard, history, annual := stubDashboardModule(), stubHistoryModule(), stubAnnualModule()
	if taxEngine.estimator != nil { // the real modules (contract tests): the real dashboard, history and annual over them
		var err error
		dashboard, err = newDashboardModule(dashboardWiring{
			tx: records.taxpayers.tx, flags: f, taxpayers: records.taxpayers.queries, estimator: taxEngine.estimator,
			limits: auth.limits, clock: taxEngine.clock,
		})
		require.NoError(t, err)
		history, err = newHistoryModule(historyWiring{
			tx: records.taxpayers.tx, flags: f, estimator: taxEngine.estimator, limits: auth.limits, clock: taxEngine.clock,
		})
		require.NoError(t, err)
		annual, err = newAnnualModule(annualWiring{
			tx: records.taxpayers.tx, taxpayers: records.taxpayers.queries, estimator: taxEngine.estimator,
			holidays: taxEngine.holidays, limits: auth.limits, logger: logger, clock: taxEngine.clock,
		})
		require.NoError(t, err)
	}
	reminders := stubRemindersModule()
	if taxEngine.holidays != nil && auth.limits != nil { // the real module over the boot snapshot (contract tests)
		var err error
		reminders, err = newRemindersModule(remindersWiring{
			env: config.EnvDev, keys: testReminderKeys(), tx: records.taxpayers.tx,
			holidays: taxEngine.holidays, limits: auth.limits, logger: logger,
		})
		require.NoError(t, err)
	}
	aiQuota := aiQuotaModule{handler: aiassisthttp.NewHandler(quotaStateStub{}, nil), extractionHandler: aiassisthttp.NewExtractionHandler(aiassisthttp.ExtractionDependencies{Extractor: extractionStub{}, Taxpayers: taxpayerCheckStub{}}), adviceHandler: aiassisthttp.NewAdviceHandler(advisorStub{}, taxpayerCheckStub{}, clock.NewSystem()), activitySuggestionHandler: aiassisthttp.NewActivitySuggestionHandler(activitySuggestionStub{}, clock.NewSystem())}
	if records.taxpayers.tx != nil {
		var err error
		var reader aiassistusecase.DocumentReader
		if len(readers) > 0 {
			reader = readers[0]
		}
		aiQuota, err = newAIQuotaModule(aiQuotaWiring{config: cfg.AI, tx: records.taxpayers.tx, clock: clock.NewSystem(), logger: logger, flags: f,
			limits: auth.limits, taxpayers: records.taxpayers.queries, categories: records.expenses.expenses, reader: reader,
			rules: adviceRulesAdapter{expenses: records.expenses.expenses}})
		require.NoError(t, err)
	}
	h, err := newHandler(cfg, deps{logger: logger, db: db, flags: f, auth: auth, taxpayers: records.taxpayers,
		incomes: records.incomes, expenses: records.expenses, taxEngine: taxEngine, dashboard: dashboard, history: history,
		annual: annual, reminders: reminders, aiQuota: aiQuota, subscriptions: subscriptions, now: time.Now})
	require.NoError(t, err)
	return h
}

type quotaStateStub struct{}

type activitySuggestionStub struct{}

func (activitySuggestionStub) Suggest(context.Context, aiassistusecase.ActivitySuggestionRequest) (aiassistusecase.ActivitySuggestionResult, error) {
	return aiassistusecase.ActivitySuggestionResult{Suggestions: []aiassistusecase.ActivitySuggestion{}}, nil
}

type extractionStub struct{}

func (extractionStub) Extract(context.Context, aiassistusecase.ExtractRequest) (aiassistusecase.Extraction, error) {
	return aiassistusecase.Extraction{}, nil
}

type advisorStub struct{}

func (advisorStub) Advise(context.Context, aiassistusecase.AdviceRequest) (aiassistusecase.AdviceResult, error) {
	return aiassistusecase.AdviceResult{}, nil
}

type taxpayerCheckStub struct{}

func (taxpayerCheckStub) CheckTaxpayer(context.Context, string, string) error { return nil }

func (quotaStateStub) State(context.Context, string) (aiassistusecase.Quota, error) {
	return aiassistusecase.Quota{AccessLevel: access.LevelTrial, ConsentVersion: "2026-12-v2"}, nil
}

// testAuthKeys are fixture keys (all one byte each), never real ones.
func testAuthKeys() config.Auth {
	key := func(b byte) config.Secret { return config.NewSecret(strings.Repeat(string(rune(b)), 32)) }
	return config.Auth{
		EmailPepper: key(0x11), EmailKey: key(0x22), EmailKeyID: 1,
		CodeKey: key(0x33), AccessTokenKey: key(0x44), AccessTokenKeyID: "k1",
	}
}

// testOutboxKeys is the fixture outbox key (all one byte), never a real one.
func testOutboxKeys() config.AuthOutbox {
	return config.AuthOutbox{Key: config.NewSecret(strings.Repeat(string(rune(0x55)), 32)), KeyID: 1}
}

// fastArgon2 keeps password hashing cheap in tests (production: OWASP defaults).
var fastArgon2 = crypto.Argon2idParams{Memory: 8 * 1024, Time: 1, Threads: 1, SaltLen: 16, KeyLen: 32}

// syncBuffer is a bytes.Buffer safe for the concurrent writes of a logger.
type syncBuffer struct {
	mu  sync.Mutex
	buf bytes.Buffer
}

func (b *syncBuffer) Write(p []byte) (int, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.Write(p)
}

func (b *syncBuffer) String() string {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.String()
}

// keysReader is a flags.Reader returning fixed keys or an error.
type keysReader struct {
	keys []string
	err  error
}

func (r keysReader) EnabledKeys(context.Context) ([]string, error) { return r.keys, r.err }

type pingOK struct{}

func (pingOK) Ping(context.Context) error { return nil }

// conforms validates rec against docs/api/openapi.yaml (the contract-test
// harness), as the operation req routes to.
func conforms(t *testing.T, req *http.Request, rec *httptest.ResponseRecorder) {
	t.Helper()
	contracttest.Load(t).Validate(t, req, rec)
}

func get(h http.Handler, target string) (*http.Request, *httptest.ResponseRecorder) {
	req := httptest.NewRequest(http.MethodGet, target, nil)
	req.RemoteAddr = "203.0.113.10:1234"
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	return req, rec
}

func TestHealthz(t *testing.T) {
	tests := []struct {
		name string
		db   health.Pinger
		want gen.HealthStatus
	}{
		{name: "database reachable", db: pingOK{},
			want: gen.HealthStatus{Status: gen.HealthStatusStatusOk, Database: gen.HealthStatusDatabaseOk, Version: version}},
		{name: "database unreachable", db: unreachableDatabase(t),
			want: gen.HealthStatus{Status: gen.HealthStatusStatusDegraded, Database: gen.HealthStatusDatabaseUnreachable, Version: version}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			req, rec := get(newTestHandler(t, testConfig(), tt.db), "/healthz")

			require.Equal(t, http.StatusOK, rec.Code)
			assert.NotEmpty(t, rec.Header().Get(middleware.RequestIDHeader))
			conforms(t, req, rec)
			var got gen.HealthStatus
			require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &got))
			assert.Equal(t, tt.want, got)
		})
	}
}

func TestStartupFallbackIsWiredIntoDependenciesWhenCorpusMissingAndFlagEnabled(t *testing.T) {
	status := probe.CheckStartup(t.Context(), activeCorpusCheckerFunc(func(context.Context, int) (bool, error) {
		return false, nil
	}), 2027, true)
	dependencies := withLegalCorpusFallback(deps{}, status)
	require.Equal(t, "corpus_missing", dependencies.legalCorpusFallback.Reason)
	assert.Equal(t, 2027, dependencies.legalCorpusFallback.FiscalYear)
}

type activeCorpusCheckerFunc func(context.Context, int) (bool, error)

func (f activeCorpusCheckerFunc) HasActiveVersion(ctx context.Context, year int) (bool, error) {
	return f(ctx, year)
}

// Every response is uncacheable, including a 404 written before any
// operation is matched (S-11, M3/M4 security gate G-1).
func TestNoStore_onResponsesOutsideTheContract(t *testing.T) {
	h := newTestHandler(t, testConfig(), pingOK{})
	for _, target := range []string{"/healthz", "/v1/not-a-route", "/healthz/../v1/flags"} {
		t.Run(target, func(t *testing.T) {
			_, rec := get(h, target)

			assert.Equal(t, "no-store", rec.Header().Get("Cache-Control"), "status %d", rec.Code)
		})
	}
}

func TestRateLimit_answers429WithRetryAfter(t *testing.T) {
	h := newTestHandler(t, testConfig(), pingOK{})
	for range testConfig().RateLimit.Burst {
		_, rec := get(h, "/healthz")
		require.Equal(t, http.StatusOK, rec.Code)
	}

	req, rec := get(h, "/healthz")

	assert.Equal(t, http.StatusTooManyRequests, rec.Code)
	assert.Equal(t, "1", rec.Header().Get("Retry-After"))
	conforms(t, req, rec)
}

func TestFlaggedModulesAreOffByDefault(t *testing.T) {
	req, rec := get(newTestHandler(t, testConfig(), pingOK{}), "/v1/me")

	assert.Equal(t, http.StatusNotFound, rec.Code)
	conforms(t, req, rec)
}

// The flags service drives the real router's gate: OFF is the 404 envelope,
// ON lets the request through to the module (here to its contract validation).
func TestFlagGate_throughTheRealRouter(t *testing.T) {
	flagtest.OnOff(t, "module_auth", func(t *testing.T, f flagtest.Static, on bool) {
		svc := flags.NewService(keysReader{keys: enabledKeys(f)})
		req := httptest.NewRequest(http.MethodPost, "/v1/auth/verify-email/resend", strings.NewReader(`{}`))
		req.Header.Set("Content-Type", "application/json")
		rec := httptest.NewRecorder()
		newFlaggedHandler(t, testConfig(), pingOK{}, svc).ServeHTTP(rec, req)

		if !on {
			flagtest.AssertHidden(t, rec)
			conforms(t, req, rec)
			return
		}
		assert.Equal(t, http.StatusBadRequest, rec.Code, "an enabled module is routed past the gate")
		conforms(t, req, rec)
	})
}

func TestEconomicActivitiesRouteIsHiddenWhenModuleActivityIsOff(t *testing.T) {
	req, rec := get(newFlaggedHandler(t, testConfig(), pingOK{}, flagtest.Static{"module_auth": true}), "/v1/economic-activities")
	flagtest.AssertHidden(t, rec)
	conforms(t, req, rec)
}

// P0-29 FU2: an operation of an enabled module that is not built (here: not
// configured, SUBSCRIPTIONS_ENABLED unset) answers exactly like a hidden module:
// no panic, no 500, nothing about its schema.
func TestNotBuilt_isHiddenEvenWithItsModuleOn(t *testing.T) {
	svc := flags.NewService(keysReader{keys: []string{"module_auth", "module_subscriptions"}})
	h := newHandlerWithSubscriptions(t, testConfig(), pingOK{}, svc, stubAuthModule(t), recordModules{
		taxpayers: stubTaxpayersModule(), incomes: stubIncomesModule(), expenses: stubExpensesModule(),
	}, stubTaxEngineModule(), logging.New(io.Discard, nil), subscriptionsModule{})

	for _, target := range []string{"/v1/subscription"} {
		req, rec := get(h, target)
		flagtest.AssertHidden(t, rec)
		conforms(t, req, rec)
	}
	req := httptest.NewRequest(http.MethodPost, "/v1/subscription/sync", nil)
	req.Header.Set("Idempotency-Key", "k")
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	flagtest.AssertHidden(t, rec)
}

func TestFlagGate_failsClosedWhenFlagsAreUnreadable(t *testing.T) {
	svc := flags.NewService(keysReader{err: errors.New("connection refused")})
	h := newFlaggedHandler(t, testConfig(), pingOK{}, svc)

	req, rec := get(h, "/v1/me")
	flagtest.AssertHidden(t, rec)
	conforms(t, req, rec)

	req, rec = get(h, "/v1/flags")
	assert.Equal(t, http.StatusInternalServerError, rec.Code)
	assert.NotContains(t, rec.Body.String(), "connection refused")
	conforms(t, req, rec)
}

func TestListEnabledFlags_servesTheFlagsService(t *testing.T) {
	svc := flags.NewService(keysReader{keys: []string{"module_taxpayers", "module_auth"}})

	req, rec := get(newFlaggedHandler(t, testConfig(), pingOK{}, svc), "/v1/flags")

	require.Equal(t, http.StatusOK, rec.Code)
	assert.JSONEq(t, `{"enabled":["module_auth","module_taxpayers"]}`, rec.Body.String())
	conforms(t, req, rec)
}

func TestListEnabledFlags_isNeverGated(t *testing.T) {
	req, rec := get(newTestHandler(t, testConfig(), pingOK{}), "/v1/flags") // every module OFF

	require.Equal(t, http.StatusOK, rec.Code)
	assert.JSONEq(t, `{"enabled":[]}`, rec.Body.String())
	conforms(t, req, rec)
}

func enabledKeys(f flagtest.Static) []string {
	keys := []string{}
	for k, on := range f {
		if on {
			keys = append(keys, k)
		}
	}
	return keys
}

func TestNewServer_hasTimeouts(t *testing.T) {
	srv := newServer(http.NotFoundHandler(), ":0", logging.New(io.Discard, nil))

	assert.Positive(t, srv.ReadHeaderTimeout)
	assert.Positive(t, srv.ReadTimeout)
	assert.Positive(t, srv.WriteTimeout)
	assert.Positive(t, srv.IdleTimeout)
	assert.Positive(t, srv.MaxHeaderBytes)
	assert.NotNil(t, srv.ErrorLog)
}

func TestServe_drainsInFlightRequestsOnShutdown(t *testing.T) {
	started := make(chan struct{})
	release := make(chan struct{})
	slow := http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		close(started)
		<-release
		w.WriteHeader(http.StatusNoContent)
	})
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	require.NoError(t, err)
	srv := newServer(slow, ln.Addr().String(), logging.New(io.Discard, nil))
	ctx, cancel := context.WithCancel(context.Background())
	served := make(chan error, 1)
	go func() { served <- serve(ctx, srv, ln, logging.New(io.Discard, nil)) }()

	status := make(chan int, 1)
	go func() {
		resp, err := http.Get("http://" + ln.Addr().String() + "/")
		if err != nil {
			status <- 0
			return
		}
		_ = resp.Body.Close()
		status <- resp.StatusCode
	}()
	<-started
	cancel()
	time.AfterFunc(50*time.Millisecond, func() { close(release) })

	assert.Equal(t, http.StatusNoContent, <-status, "the in-flight request completes")
	assert.NoError(t, <-served, "a requested shutdown is not an error")
	resp, err := http.Get("http://" + ln.Addr().String() + "/")
	if err == nil {
		_ = resp.Body.Close()
	}
	assert.Error(t, err, "the listener is closed")
}

// unreachableDatabase is the real readiness adapter over a pool whose server
// refuses connections.
func unreachableDatabase(t *testing.T) health.Pinger {
	t.Helper()
	pool, err := openDatabase(config.Config{DatabaseURL: config.NewSecret(
		"postgres://cc_app:pw@127.0.0.1:1/control_contable?sslmode=disable&connect_timeout=1")})
	require.NoError(t, err, "opening the pool must not need the database")
	t.Cleanup(func() { assert.NoError(t, pool.Close()) })
	return pgdb.NewPinger(pool)
}

func TestOpenDatabase_rejectsMalformedURL(t *testing.T) {
	_, err := openDatabase(config.Config{DatabaseURL: config.NewSecret("postgres://u:pw@host:notaport/db")})
	assert.ErrorIs(t, err, pgdb.ErrInvalidDSN)
}

// withAuthKeys adds fixture auth keys (hex, all one byte) to env.
func withAuthKeys(env map[string]string) map[string]string {
	for i, name := range []string{"AUTH_EMAIL_PEPPER", "AUTH_EMAIL_KEY", "AUTH_CODE_KEY", "AUTH_ACCESS_TOKEN_KEY", "AUTH_OUTBOX_KEY"} {
		env[name] = strings.Repeat(string("0123456789"[i])+"a", 32)
	}
	return env
}

func TestRun_reportsMalformedDatabaseURL(t *testing.T) {
	env := withAuthKeys(map[string]string{"APP_ENV": "dev", "DATABASE_URL": "postgres://u:pw@host:notaport/db"})
	err := run(context.Background(), func(k string) (string, bool) { v, ok := env[k]; return v, ok }, io.Discard)

	assert.ErrorIs(t, err, pgdb.ErrInvalidDSN)
}

// Outside dev a role that cannot be verified is refused: the process does not start.
func TestRun_refusesToStartWhenTheRuntimeRoleCannotBeVerified(t *testing.T) {
	env := withReminderKeys(withTaxpayersKeys(withAuthKeys(map[string]string{ //nolint:gosec // G101: fake password of a test fixture; the port is closed.
		"APP_ENV": "staging", "TRUSTED_PROXY_HOPS": "0",
		"DATABASE_URL": "postgres://cc_app:s3cr3t-pw@127.0.0.1:1/control_contable?sslmode=verify-full&connect_timeout=1",
	})))
	err := run(context.Background(), func(k string) (string, bool) { v, ok := env[k]; return v, ok }, io.Discard)

	require.Error(t, err)
	assert.Contains(t, err.Error(), "runtime database role")
	assert.NotContains(t, err.Error(), "s3cr3t-pw")
}

func TestRun_reportsConfigErrors(t *testing.T) {
	err := run(context.Background(), func(string) (string, bool) { return "", false }, io.Discard)

	require.Error(t, err)
	assert.True(t, strings.Contains(err.Error(), "APP_ENV"), err.Error())
	assert.Contains(t, err.Error(), "AUTH_EMAIL_PEPPER", "the auth keys are reported in the same error")
}
