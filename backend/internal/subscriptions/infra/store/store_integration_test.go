//go:build integration

package store_test

import (
	"context"
	"database/sql"
	"os"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/sync/errgroup"

	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/store"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/usecase"
	"github.com/romodevx/control-contable/backend/migrations"
)

func TestMain(m *testing.M) {
	os.Exit(pgtest.Main(m, pgtest.WithMigrator(migrations.Up)))
}

// This suite's own fixture ids; every test gets its own cloned database.
const (
	userA = domain.UserID("0199d4a2-0000-7000-8000-000000073a0a")
	userB = domain.UserID("0199d4a2-0000-7000-8000-000000073a0b")
)

// registerSQL is sign-up as cc_app under the new user's context; every stored value
// derives from the id (no literal looks like a secret).
const registerSQL = `
WITH v(id, digest) AS (SELECT $1::uuid, sha256(convert_to($1::text, 'UTF8')))
INSERT INTO users (id, email_hash, email_encrypted, email_key_id, password_hash, name)
SELECT id, digest, '\x0001'::bytea || digest || digest, 1,
       '$argon2id$v=19$m=8,t=1,p=1$' || rtrim(encode(digest, 'base64'), '=') || '$' || rtrim(encode(digest, 'base64'), '='),
       'Fixture'
FROM v`

var t0 = time.Now().UTC().Truncate(time.Millisecond)

type hasher struct{}

func (hasher) Hash(user domain.UserID) string { return "h-" + string(user)[30:] }

// source answers each customer from a function, so a test decides what RevenueCat
// "says" at every read.
type source struct {
	read func(ctx context.Context, user domain.UserID) (domain.Snapshot, error)
}

func (s source) GetSnapshot(ctx context.Context, customerID string, _ domain.ReadPurpose) (domain.Snapshot, error) {
	return s.read(ctx, domain.UserID(customerID))
}

type env struct {
	db      *pgtest.Database
	webhook *sql.DB
	units   *pgdb.TxManager
}

func newEnv(t *testing.T) env {
	t.Helper()
	db := pgtest.NewDatabase(t)
	app := db.Connect(t, pgtest.RoleApp)
	for _, user := range []domain.UserID{userA, userB} {
		require.NoError(t, pgtest.AsUser(t.Context(), app, string(user), func(tx *sql.Tx) error {
			_, err := tx.ExecContext(t.Context(), registerSQL, string(user))
			return err
		}))
	}
	webhook := db.Connect(t, pgtest.RoleWebhook)
	units, err := pgdb.NewTxManager(webhook)
	require.NoError(t, err)
	return env{db: db, webhook: webhook, units: units}
}

func (e env) syncer(t *testing.T, src usecase.CustomerSource) *usecase.Syncer {
	t.Helper()
	s, err := usecase.NewSyncer(usecase.SyncDeps{
		Source: src, Units: e.units, System: e.units, Directory: store.NewDirectory(), State: store.NewState(),
		Hasher: hasher{},
		Policy: usecase.Policy{
			EntitlementKey: "pro", ProductPeriods: map[string]string{"cc_pro_monthly": "monthly"},
			AcceptedEnvironments: []string{"SANDBOX", "PRODUCTION"},
		},
	})
	require.NoError(t, err)
	return s
}

func active(id string, ends time.Time) domain.Subscription {
	return domain.Subscription{
		ID: id, ProductID: "cc_pro_monthly", EntitlementKeys: []string{"pro"}, Store: "app_store",
		Environment: "production", State: domain.StateActive, GivesAccess: true, WillRenew: true, ExpiresAt: &ends,
	}
}

func snapshot(user domain.UserID, readAt time.Time, subs ...domain.Subscription) domain.Snapshot {
	return domain.Snapshot{CustomerID: string(user), Aliases: []string{string(user)}, ReadAt: readAt, Subscriptions: subs}
}

type stored struct {
	state   string
	stateAt time.Time
	holds   bool
	subID   string
}

// read returns the user's mirror and pro row as cc_webhook sees them.
func (e env) read(t *testing.T, user domain.UserID) stored {
	t.Helper()
	var s stored
	require.NoError(t, pgtest.AsUser(t.Context(), e.webhook, string(user), func(tx *sql.Tx) error {
		err := tx.QueryRowContext(t.Context(), `SELECT state, rc_state_at FROM subscriptions WHERE user_id = $1`, string(user)).
			Scan(&s.state, &s.stateAt)
		if err != nil && err != sql.ErrNoRows {
			return err
		}
		err = tx.QueryRowContext(t.Context(),
			`SELECT rc_original_transaction_id FROM entitlements WHERE user_id = $1 AND kind = 'pro'`, string(user)).Scan(&s.subID)
		if err == sql.ErrNoRows {
			return nil
		}
		s.holds = err == nil
		return err
	}))
	return s
}

// audit returns the user's entitlement audit as "action/source", read as cc_comp_admin.
func (e env) audit(t *testing.T, user domain.UserID) []string {
	t.Helper()
	owner := e.db.Connect(t, pgtest.RoleOwner)
	tx, err := owner.BeginTx(t.Context(), nil)
	require.NoError(t, err)
	defer func() { _ = tx.Rollback() }()
	_, err = tx.ExecContext(t.Context(), `SET LOCAL ROLE cc_comp_admin`)
	require.NoError(t, err)
	rows, err := tx.QueryContext(t.Context(), `SELECT action || '/' || source FROM entitlement_audit WHERE user_id = $1 ORDER BY at, id`, string(user))
	require.NoError(t, err)
	defer func() { _ = rows.Close() }()
	var out []string
	for rows.Next() {
		var entry string
		require.NoError(t, rows.Scan(&entry))
		out = append(out, entry)
	}
	require.NoError(t, rows.Err())
	return out
}

func TestSync_GrantRenewRevokeAuditedAsRevenueCat(t *testing.T) {
	e := newEnv(t)
	ends := t0.Add(30 * 24 * time.Hour)
	reads := []domain.Snapshot{
		snapshot(userA, t0, active(" sub-1 ", ends)),
		snapshot(userA, t0.Add(time.Second), active("sub-1", ends.Add(30*24*time.Hour))),
		snapshot(userA, t0.Add(2*time.Second)),
	}
	var next atomic.Int32
	s := e.syncer(t, source{read: func(context.Context, domain.UserID) (domain.Snapshot, error) {
		return reads[next.Add(1)-1], nil
	}})

	for range reads {
		_, err := s.SyncUser(t.Context(), userA, domain.PurposeSync)
		require.NoError(t, err)
	}

	got := e.read(t, userA)
	assert.Equal(t, "none", got.state)
	assert.False(t, got.holds)
	assert.Equal(t, []string{"granted/revenuecat", "updated/revenuecat", "revoked/revenuecat"}, e.audit(t, userA),
		"a revocation by RevenueCat is never audited as an account deletion")
}

func TestSync_StoresTheTrimmedSubscriptionID(t *testing.T) {
	e := newEnv(t)
	s := e.syncer(t, source{read: func(context.Context, domain.UserID) (domain.Snapshot, error) {
		return snapshot(userA, t0, active("\tsub-1 ", t0.Add(time.Hour))), nil
	}})

	_, err := s.SyncUser(t.Context(), userA, domain.PurposeSync)

	require.NoError(t, err)
	assert.Equal(t, "sub-1", e.read(t, userA).subID)
}

// ADR-0019 D3: a read sent earlier but answered later (a refund not yet visible to it)
// never overwrites the newer state.
func TestSync_SlowOlderReadAnsweredLastLoses(t *testing.T) {
	e := newEnv(t)
	newerDone := make(chan struct{})
	var calls atomic.Int32
	s := e.syncer(t, source{read: func(ctx context.Context, _ domain.UserID) (domain.Snapshot, error) {
		if calls.Add(1) == 1 {
			// The older read: sent first, answered after the newer one was applied.
			select {
			case <-newerDone:
			case <-ctx.Done():
				return domain.Snapshot{}, ctx.Err()
			}
			return snapshot(userA, t0, active("sub-1", t0.Add(time.Hour))), nil
		}
		return snapshot(userA, t0.Add(time.Second)), nil
	}})

	var g errgroup.Group
	g.Go(func() error {
		_, err := s.SyncUser(t.Context(), userA, domain.PurposeWebhook)
		return err
	})
	require.Eventually(t, func() bool { return calls.Load() > 0 }, 10*time.Second, time.Millisecond,
		"the older read never started")
	_, err := s.SyncUser(t.Context(), userA, domain.PurposeWebhook)
	require.NoError(t, err)
	close(newerDone)
	require.NoError(t, g.Wait())

	got := e.read(t, userA)
	assert.Equal(t, "none", got.state)
	assert.True(t, got.stateAt.Equal(t0.Add(time.Second)))
	assert.False(t, got.holds, "the stale active read lost")
}

// Fifty concurrent reads of one user, sent at distinct instants and applied in any
// order: the stored state is exactly the read sent last.
func TestSync_FiftyParallelReadsKeepTheNewestSentRead(t *testing.T) {
	e := newEnv(t)
	const reads = 50
	var seq atomic.Int32
	s := e.syncer(t, source{read: func(context.Context, domain.UserID) (domain.Snapshot, error) {
		n := seq.Add(1)
		readAt := t0.Add(time.Duration(n) * time.Millisecond)
		time.Sleep(time.Duration((reads-n)%7) * time.Millisecond) // answers out of order
		if n%2 == 0 {
			return snapshot(userA, readAt, active("sub-1", t0.Add(time.Hour))), nil
		}
		return snapshot(userA, readAt), nil
	}})

	var g errgroup.Group
	for range reads {
		g.Go(func() error {
			_, err := s.SyncUser(t.Context(), userA, domain.PurposeWebhook)
			return err
		})
	}
	require.NoError(t, g.Wait())

	got := e.read(t, userA)
	assert.True(t, got.stateAt.Equal(t0.Add(reads*time.Millisecond)), "rc_state_at is the newest sent read")
	assert.Equal(t, "active", got.state, "read 50 (even) is active")
	assert.True(t, got.holds)
}

// A subscription transferred from A to B: whichever user is pulled first, and
// concurrently, the pro row moves without ever being held twice or stolen.
func TestSync_TransferInEitherOrderNeverHasTwoHolders(t *testing.T) {
	orders := map[string]func(t *testing.T, s *usecase.Syncer){
		"destination first (holder re-pull)": func(t *testing.T, s *usecase.Syncer) {
			_, err := s.SyncUser(t.Context(), userB, domain.PurposeWebhook)
			require.NoError(t, err)
			_, err = s.SyncUser(t.Context(), userA, domain.PurposeWebhook)
			require.NoError(t, err)
		},
		"source first": func(t *testing.T, s *usecase.Syncer) {
			_, err := s.SyncUser(t.Context(), userA, domain.PurposeWebhook)
			require.NoError(t, err)
			_, err = s.SyncUser(t.Context(), userB, domain.PurposeWebhook)
			require.NoError(t, err)
		},
		"concurrent": func(t *testing.T, s *usecase.Syncer) {
			var g errgroup.Group
			for range 10 {
				g.Go(func() error { _, err := s.SyncUser(t.Context(), userB, domain.PurposeWebhook); return err })
				g.Go(func() error { _, err := s.SyncUser(t.Context(), userA, domain.PurposeWebhook); return err })
			}
			require.NoError(t, g.Wait())
		},
	}
	for name, run := range orders {
		t.Run(name, func(t *testing.T) {
			e := newEnv(t)
			ends := t0.Add(30 * 24 * time.Hour)
			var transferred atomic.Bool
			var clock atomic.Int64
			var mu sync.Mutex
			s := e.syncer(t, source{read: func(_ context.Context, user domain.UserID) (domain.Snapshot, error) {
				mu.Lock()
				defer mu.Unlock()
				readAt := t0.Add(time.Duration(clock.Add(1)) * time.Millisecond)
				holder := userA
				if transferred.Load() {
					holder = userB
				}
				if user == holder {
					return snapshot(user, readAt, active("sub-1", ends)), nil
				}
				return snapshot(user, readAt), nil
			}})
			_, err := s.SyncUser(t.Context(), userA, domain.PurposeSync)
			require.NoError(t, err)
			require.True(t, e.read(t, userA).holds)

			transferred.Store(true)
			run(t, s)

			assert.False(t, e.read(t, userA).holds, "the source let go")
			got := e.read(t, userB)
			assert.True(t, got.holds, "the destination holds it")
			assert.Equal(t, "sub-1", got.subID)
		})
	}
}

func TestDirectory_ResolvesOnlyExistingUsers(t *testing.T) {
	e := newEnv(t)
	stranger := domain.UserID("0199d4a2-0000-7000-8000-000000073aff")
	var found []domain.UserID
	err := e.units.System(t.Context(), func(ctx context.Context) error {
		var err error
		found, err = store.NewDirectory().ExistingUsers(ctx, []domain.UserID{userB, stranger, userA})
		return err
	})
	require.NoError(t, err)
	assert.Equal(t, []domain.UserID{userA, userB}, found)

	err = e.units.System(t.Context(), func(ctx context.Context) error {
		_, err := store.NewDirectory().ExistingUsers(ctx, []domain.UserID{"not-a-uuid'}"})
		return err
	})
	require.ErrorContains(t, err, "user id")
}
