package usecase

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"slices"
	"sync"
	"time"

	"github.com/romodevx/control-contable/backend/internal/platform/tx"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
)

const (
	userA = domain.UserID("0190f2a4-7c1e-7b3a-9d2e-00000000000a")
	userB = domain.UserID("0190f2a4-7c1e-7b3a-9d2e-00000000000b")
	userC = domain.UserID("0190f2a4-7c1e-7b3a-9d2e-00000000000c")
)

var t0 = time.Date(2026, 12, 19, 12, 0, 0, 0, time.UTC)

// unitKey marks a ctx inside a fake unit of work.
type unitKey struct{}

type unit struct {
	user   string
	system bool
}

func inUnit(ctx context.Context) (unit, bool) {
	u, ok := ctx.Value(unitKey{}).(unit)
	return u, ok
}

// fakeUnits runs work in a pretend transaction: the state store's writes are
// buffered and only applied when work returns nil (rollback otherwise).
type fakeUnits struct {
	mu    sync.Mutex
	store *fakeState
	users []string
}

var (
	_ tx.Manager       = (*fakeUnits)(nil)
	_ tx.SystemManager = (*fakeUnits)(nil)
)

func (u *fakeUnits) ReadWrite(ctx context.Context, userID string, work tx.Work) error {
	return u.run(ctx, unit{user: userID}, work)
}

func (u *fakeUnits) ReadOnly(ctx context.Context, userID string, work tx.Work) error {
	return u.run(ctx, unit{user: userID}, work)
}

func (u *fakeUnits) System(ctx context.Context, work tx.Work) error {
	return u.run(ctx, unit{system: true}, work)
}

func (u *fakeUnits) run(ctx context.Context, un unit, work tx.Work) error {
	if _, nested := inUnit(ctx); nested {
		return errors.New("fake units: nested unit of work")
	}
	u.mu.Lock()
	u.users = append(u.users, un.user)
	u.mu.Unlock()
	if u.store != nil {
		u.store.begin()
	}
	err := work(context.WithValue(ctx, unitKey{}, un))
	if u.store != nil {
		u.store.end(err == nil)
	}
	return err
}

// fakeSource serves snapshots per customer and records that no read ran inside a
// unit of work (ADR-0019 D3, threat model T13).
type fakeSource struct {
	mu        sync.Mutex
	snapshots map[domain.UserID]domain.Snapshot
	errs      map[domain.UserID]error
	calls     []domain.UserID
	purposes  []domain.ReadPurpose
	inTx      bool
	// block holds a user's read until ctx is done (a slow, not down, RevenueCat).
	block map[domain.UserID]bool
	// clock, when set, stamps every snapshot's ReadAt (a fresh read per call).
	clock func() time.Time
}

func (f *fakeSource) GetSnapshot(ctx context.Context, customerID string, purpose domain.ReadPurpose) (domain.Snapshot, error) {
	f.mu.Lock()
	blocked := f.block[domain.UserID(customerID)]
	f.mu.Unlock()
	if blocked {
		<-ctx.Done()
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	if _, ok := inUnit(ctx); ok {
		f.inTx = true
	}
	if err := ctx.Err(); err != nil {
		return domain.Snapshot{}, err
	}
	id := domain.UserID(customerID)
	f.calls = append(f.calls, id)
	f.purposes = append(f.purposes, purpose)
	if err := f.errs[id]; err != nil {
		return domain.Snapshot{}, err
	}
	snap, ok := f.snapshots[id]
	if !ok {
		snap = domain.Snapshot{CustomerID: customerID, ReadAt: t0}
	}
	if f.clock != nil {
		snap.ReadAt = f.clock()
	}
	return snap, nil
}

type fakeDirectory struct {
	mu      sync.Mutex
	users   []domain.UserID
	holders map[string]domain.UserID
	state   *fakeState // when set, the holder comes from the stored pro rows
	err     error
}

func (d *fakeDirectory) ExistingUsers(ctx context.Context, ids []domain.UserID) ([]domain.UserID, error) {
	if u, ok := inUnit(ctx); !ok || !u.system {
		return nil, errors.New("fake directory: outside a System unit of work")
	}
	if d.err != nil {
		return nil, d.err
	}
	var out []domain.UserID
	for _, id := range ids {
		if slices.Contains(d.users, id) {
			out = append(out, id)
		}
	}
	slices.Sort(out)
	return out, nil
}

func (d *fakeDirectory) ProHolder(ctx context.Context, subscriptionID string) (domain.UserID, bool, error) {
	if u, ok := inUnit(ctx); !ok || !u.system {
		return "", false, errors.New("fake directory: outside a System unit of work")
	}
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.state != nil {
		holder, ok := d.state.holder(subscriptionID)
		return holder, ok, nil
	}
	holder, ok := d.holders[subscriptionID]
	return holder, ok, nil
}

type proRow struct {
	grant ProGrant
}

// fakeState is the subscriptions + entitlements tables with transactional writes and
// the unique pro index on the subscription id.
type fakeState struct {
	mu        sync.Mutex
	mirrors   map[domain.UserID]Mirror
	pros      map[domain.UserID]proRow
	pending   []func()
	locks     []domain.UserID
	audits    []string
	grantErr  error
	conflicts int // GrantPro calls that hit the unique index
	attempts  map[domain.UserID]time.Time
	failures  map[domain.UserID]int
}

func newFakeState() *fakeState {
	return &fakeState{
		mirrors: map[domain.UserID]Mirror{}, pros: map[domain.UserID]proRow{},
		attempts: map[domain.UserID]time.Time{}, failures: map[domain.UserID]int{},
	}
}

func (s *fakeState) MarkAttempt(ctx context.Context, user domain.UserID, at time.Time) (int, error) {
	if err := s.requireUser(ctx, user); err != nil {
		return 0, err
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if _, ok := s.mirrors[user]; !ok {
		return 0, nil
	}
	n := s.failures[user] + 1
	s.pending = append(s.pending, func() {
		s.attempts[user] = at
		s.failures[user] = n
	})
	return n, nil
}

func (s *fakeState) begin() {
	s.mu.Lock()
	s.pending = nil
	s.mu.Unlock()
}

func (s *fakeState) end(commit bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if commit {
		for _, apply := range s.pending {
			apply()
		}
	}
	s.pending = nil
}

func (s *fakeState) requireUser(ctx context.Context, user domain.UserID) error {
	u, ok := inUnit(ctx)
	if !ok || u.system || u.user != string(user) {
		return errors.New("fake state: outside the user's unit of work")
	}
	return nil
}

func (s *fakeState) Lock(ctx context.Context, user domain.UserID) error {
	if err := s.requireUser(ctx, user); err != nil {
		return err
	}
	s.mu.Lock()
	s.locks = append(s.locks, user)
	s.mu.Unlock()
	return nil
}

func (s *fakeState) StateAt(ctx context.Context, user domain.UserID) (time.Time, bool, error) {
	if err := s.requireUser(ctx, user); err != nil {
		return time.Time{}, false, err
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	m, ok := s.mirrors[user]
	return m.StateAt, ok, nil
}

func (s *fakeState) Upsert(ctx context.Context, m Mirror) (bool, error) {
	if err := s.requireUser(ctx, m.UserID); err != nil {
		return false, err
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if stored, ok := s.mirrors[m.UserID]; ok && !m.StateAt.After(stored.StateAt) {
		return false, nil
	}
	s.pending = append(s.pending, func() {
		s.mirrors[m.UserID] = m
		delete(s.failures, m.UserID)
	})
	return true, nil
}

func (s *fakeState) Pro(ctx context.Context, user domain.UserID) (ProState, error) {
	if err := s.requireUser(ctx, user); err != nil {
		return ProState{}, err
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	row, ok := s.pros[user]
	if !ok {
		return ProState{}, nil
	}
	return ProState{Held: true, EndsAt: row.grant.EndsAt}, nil
}

func (s *fakeState) GrantPro(ctx context.Context, user domain.UserID, grant ProGrant) error {
	if err := s.requireUser(ctx, user); err != nil {
		return err
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.grantErr != nil {
		return s.grantErr
	}
	for holder, row := range s.pros {
		if holder != user && row.grant.SubscriptionID == grant.SubscriptionID {
			s.conflicts++
			return ErrHolderConflict
		}
	}
	s.pending = append(s.pending, func() {
		s.pros[user] = proRow{grant: grant}
		s.audits = append(s.audits, "granted/"+string(user))
	})
	return nil
}

func (s *fakeState) RevokePro(ctx context.Context, user domain.UserID) error {
	if err := s.requireUser(ctx, user); err != nil {
		return err
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	s.pending = append(s.pending, func() {
		delete(s.pros, user)
		s.audits = append(s.audits, "revoked/"+string(user))
	})
	return nil
}

func (s *fakeState) holder(subscriptionID string) (domain.UserID, bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for user, row := range s.pros {
		if row.grant.SubscriptionID == subscriptionID {
			return user, true
		}
	}
	return "", false
}

// fakeHasher is a readable stand-in for the keyed hash.
type fakeHasher struct{}

// Hash keeps the last six characters (a uuid's distinguishing tail).
func (fakeHasher) Hash(user domain.UserID) string {
	s := string(user)
	return "h:" + s[max(len(s)-6, 0):]
}

// syncBuffer is a goroutine-safe log sink.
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

func newLogger(buf *syncBuffer) *slog.Logger {
	return slog.New(slog.NewJSONHandler(buf, &slog.HandlerOptions{Level: slog.LevelDebug}))
}

// activeSub is a granting app_store subscription ending at ends.
func activeSub(id string, ends time.Time) domain.Subscription {
	return domain.Subscription{
		ID: id, ProductID: "cc_pro_monthly", EntitlementKeys: []string{"pro"}, Store: "app_store",
		Environment: "production", State: domain.StateActive, GivesAccess: true, WillRenew: true, ExpiresAt: &ends,
	}
}

func snapshotOf(customer domain.UserID, readAt time.Time, subs ...domain.Subscription) domain.Snapshot {
	return domain.Snapshot{CustomerID: string(customer), Aliases: []string{string(customer)}, ReadAt: readAt, Subscriptions: subs}
}

func testPolicy() Policy {
	return Policy{
		EntitlementKey:       "pro",
		ProductPeriods:       map[string]string{"cc_pro_monthly": "monthly"},
		AcceptedEnvironments: []string{"SANDBOX", "PRODUCTION"},
	}
}

// syncEnv is a Syncer over fakes.
type syncEnv struct {
	syncer    *Syncer
	source    *fakeSource
	directory *fakeDirectory
	state     *fakeState
	units     *fakeUnits
	logs      *syncBuffer
}

func newSyncEnv(t interface{ Fatal(...any) }, policy Policy, users ...domain.UserID) syncEnv {
	state := newFakeState()
	units := &fakeUnits{store: state}
	env := syncEnv{
		source:    &fakeSource{snapshots: map[domain.UserID]domain.Snapshot{}, errs: map[domain.UserID]error{}},
		directory: &fakeDirectory{users: users, holders: map[string]domain.UserID{}, state: state},
		state:     state, units: units, logs: &syncBuffer{},
	}
	syncer, err := NewSyncer(SyncDeps{
		Source: env.source, Units: units, System: units, Directory: env.directory, State: state,
		Hasher: fakeHasher{}, Policy: policy, Logger: newLogger(env.logs),
	})
	if err != nil {
		t.Fatal(err)
	}
	env.syncer = syncer
	return env
}
