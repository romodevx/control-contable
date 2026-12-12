// Package store implements the metadata ledger repository for AI metering.
package store

import (
	"context"
	"fmt"
	"time"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
)

// Store implements the ai_usage ledger port using the caller's RLS transaction.
type Store struct{}

var _ usecase.QuotaLedger = Store{}

// New returns a stateless ledger repository.
func New() Store { return Store{} }

type usageRow struct {
	UserID          string    `gorm:"column:user_id"`
	Kind            string    `gorm:"column:kind"`
	Model           string    `gorm:"column:model"`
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

// Insert appends one metadata-only usage entry.
func (Store) Insert(ctx context.Context, record usecase.UsageRecord) error {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return err
	}
	row := usageRow{
		UserID: record.UserID, Kind: string(record.Kind), Model: record.Usage.Model,
		InputTokens: record.Usage.InputTokens, OutputTokens: record.Usage.OutputTokens,
		CacheReadTokens: record.Usage.CacheReadTokens, CostMicroUSD: record.CostMicroUSD,
		Outcome: string(record.Outcome),
	}
	if record.RequestID != "" {
		row.RequestID = &record.RequestID
	}
	if err := db.Create(&row).Error; err != nil {
		return fmt.Errorf("aiassist store: insert usage: %w", err)
	}
	return nil
}
