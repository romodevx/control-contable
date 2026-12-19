// Package store implements the metadata ledger repository for AI metering.
package store

import (
	"context"
	"fmt"
	"time"

	"gorm.io/gorm/clause"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
)

// Store implements the ai_usage ledger port using the caller's RLS transaction.
type Store struct{}

var _ usecase.QuotaLedger = Store{}
var _ usecase.ConsentStore = Store{}
var _ usecase.IdempotencyStore = Store{}

// New returns a stateless ledger repository.
func New() Store { return Store{} }

type consentRow struct {
	// ai_consents has no primary key; active rows use a partial unique index.
	UserID      string     `gorm:"column:user_id"`
	Version     string     `gorm:"column:version"`
	AcceptedAt  time.Time  `gorm:"column:accepted_at"`
	WithdrawnAt *time.Time `gorm:"column:withdrawn_at"`
}

func (consentRow) TableName() string { return "ai_consents" }

type idempotencyRow struct {
	UserID    string    `gorm:"column:user_id;primaryKey"`
	Kind      string    `gorm:"column:kind;primaryKey"`
	KeyHash   []byte    `gorm:"column:key_hash;primaryKey"`
	CreatedAt time.Time `gorm:"column:created_at"`
}

func (idempotencyRow) TableName() string { return "ai_idempotency_keys" }

// HasAccepted checks the current notice version using the caller's RLS transaction.
func (Store) HasAccepted(ctx context.Context, userID string, version domain.ConsentVersion) (bool, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return false, err
	}
	var count int64
	if err := db.Model(&consentRow{}).Where("user_id = ? AND version = ? AND withdrawn_at IS NULL", userID, version).Count(&count).Error; err != nil {
		return false, fmt.Errorf("aiassist store: check consent: %w", err)
	}
	return count > 0, nil
}

// Accept records current-version consent without duplicating an existing acceptance.
func (Store) Accept(ctx context.Context, userID string, version domain.ConsentVersion) error {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return err
	}
	const query = `INSERT INTO ai_consents (user_id, version) VALUES (?, ?) ON CONFLICT (user_id, version) WHERE withdrawn_at IS NULL DO NOTHING`
	if err := db.Exec(query, userID, string(version)).Error; err != nil {
		return fmt.Errorf("aiassist store: accept consent: %w", err)
	}
	return nil
}

// Withdraw marks all currently active consent rows for this user, preserving each row.
func (Store) Withdraw(ctx context.Context, userID string, at time.Time) error {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return err
	}
	if err := db.Model(&consentRow{}).Where("user_id = ? AND withdrawn_at IS NULL", userID).
		Update("withdrawn_at", at).Error; err != nil {
		return fmt.Errorf("aiassist store: withdraw consent: %w", err)
	}
	return nil
}

// Claim stores only the SHA-256 digest and permits reuse after the 24-hour window.
// It relies on READ COMMITTED isolation, the primary key, and ON CONFLICT DO NOTHING
// to ensure only one concurrent caller claims a key. Callers must invoke it in a
// short transaction and must never keep that transaction open around a provider call.
func (Store) Claim(ctx context.Context, userID, kind string, keyHash [32]byte, now time.Time) (bool, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return false, err
	}
	cutoff := now.Add(-24 * time.Hour)
	if err := db.Where("user_id = ? AND kind = ? AND key_hash = ? AND created_at <= ?", userID, kind, keyHash[:], cutoff).
		Delete(&idempotencyRow{}).Error; err != nil {
		return false, fmt.Errorf("aiassist store: expire idempotency key: %w", err)
	}
	row := idempotencyRow{UserID: userID, Kind: kind, KeyHash: keyHash[:], CreatedAt: now}
	result := db.Clauses(clause.OnConflict{DoNothing: true}).Create(&row)
	if result.Error != nil {
		return false, fmt.Errorf("aiassist store: claim idempotency key: %w", result.Error)
	}
	return result.RowsAffected > 0, nil
}

// Release deletes one caller-owned idempotency claim using the caller's RLS transaction.
func (Store) Release(ctx context.Context, userID, kind string, keyHash [32]byte) error {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return err
	}
	if err := db.Where("user_id = ? AND kind = ? AND key_hash = ?", userID, kind, keyHash[:]).
		Delete(&idempotencyRow{}).Error; err != nil {
		return fmt.Errorf("aiassist store: release idempotency key: %w", err)
	}
	return nil
}

type usageRow struct {
	UserID          string    `gorm:"column:user_id"`
	Kind            string    `gorm:"column:kind"`
	Model           string    `gorm:"column:model"`
	PromptVersion   string    `gorm:"column:prompt_version"`
	CorpusVersion   *string   `gorm:"column:corpus_version"`
	InputTokens     int64     `gorm:"column:input_tokens"`
	OutputTokens    int64     `gorm:"column:output_tokens"`
	CacheReadTokens int64     `gorm:"column:cache_read_tokens"`
	CostMicroUSD    int64     `gorm:"column:cost_micro_usd"`
	Outcome         string    `gorm:"column:outcome"`
	RequestID       *string   `gorm:"column:request_id"`
	CreatedAt       time.Time `gorm:"column:created_at"`
}

func (usageRow) TableName() string { return "ai_usage" }

// LockUser acquires a transaction-scoped lock in the ai_usage advisory-key namespace.
// PostgreSQL hashes a namespaced UUID into a stable signed 64-bit lock key.
func (Store) LockUser(ctx context.Context, userID string) error {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return err
	}
	const query = "SELECT pg_advisory_xact_lock(hashtextextended('ai_usage:' || ?::text, 0))"
	if err := db.Exec(query, userID).Error; err != nil {
		return fmt.Errorf("aiassist store: acquire quota lock: %w", err)
	}
	return nil
}

// CountOK counts successful ledger entries of kind at or after since. A nil
// since means the lifetime trial window.
func (Store) CountOK(ctx context.Context, userID string, kind domain.Kind, since *time.Time) (int, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return 0, err
	}
	query := db.Model(&usageRow{}).Where("user_id = ? AND kind = ? AND outcome = 'ok'", userID, kind)
	if since != nil {
		query = query.Where("created_at >= ?", *since)
	}
	var count int64
	if err := query.Count(&count).Error; err != nil {
		return 0, fmt.Errorf("aiassist store: count successful usage: %w", err)
	}
	return int(count), nil
}

// CountBilledSince counts provider calls with reported token usage since one instant.
func (Store) CountBilledSince(ctx context.Context, userID string, since time.Time) (int, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return 0, err
	}
	var count int64
	if err := db.Model(&usageRow{}).Where("user_id = ? AND created_at >= ? AND (input_tokens > 0 OR output_tokens > 0)", userID, since).Count(&count).Error; err != nil {
		return 0, fmt.Errorf("aiassist store: count billed usage: %w", err)
	}
	return int(count), nil
}

// CostSince sums this user's metered integer micro-USD values from since onward.
func (Store) CostSince(ctx context.Context, userID string, since time.Time) (int64, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return 0, err
	}
	var total int64
	if err := db.Model(&usageRow{}).Where("user_id = ? AND created_at >= ?", userID, since).
		Select("COALESCE(SUM(cost_micro_usd), 0)").Scan(&total).Error; err != nil {
		return 0, fmt.Errorf("aiassist store: sum user cost: %w", err)
	}
	return total, nil
}

// GlobalCostOn reads the global aggregate for one America/Mexico_City calendar day.
func (Store) GlobalCostOn(ctx context.Context, day time.Time) (int64, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return 0, err
	}
	var total int64
	if err := db.Raw("SELECT COALESCE((SELECT cost_micro_usd FROM ai_daily_spend WHERE day = ?), 0)", day.Format("2006-01-02")).Scan(&total).Error; err != nil {
		return 0, fmt.Errorf("aiassist store: sum global cost: %w", err)
	}
	return total, nil
}

// Insert appends one metadata-only usage entry.
func (Store) Insert(ctx context.Context, record usecase.UsageRecord) error {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return err
	}
	row := usageRow{
		UserID: record.UserID, Kind: string(record.Kind), Model: record.Usage.Model, PromptVersion: record.PromptVersion,
		InputTokens: record.Usage.InputTokens, OutputTokens: record.Usage.OutputTokens,
		CacheReadTokens: record.Usage.CacheReadTokens, CostMicroUSD: record.CostMicroUSD,
		Outcome: string(record.Outcome),
	}
	if record.CorpusVersion != "" {
		row.CorpusVersion = &record.CorpusVersion
	}
	if record.RequestID != "" {
		row.RequestID = &record.RequestID
	}
	if err := db.Create(&row).Error; err != nil {
		return fmt.Errorf("aiassist store: insert usage: %w", err)
	}
	return nil
}
