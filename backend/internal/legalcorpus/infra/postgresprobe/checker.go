// Package postgresprobe implements the read-only legal corpus startup port.
package postgresprobe

import (
	"context"
	"database/sql"
	"fmt"
)

// Checker queries the active corpus through the runtime database connection.
type Checker struct {
	db *sql.DB
}

// New creates a checker backed by the supplied runtime database pool.
func New(db *sql.DB) Checker { return Checker{db: db} }

// HasActiveVersion reports whether the fiscal year has an active corpus version.
func (c Checker) HasActiveVersion(ctx context.Context, fiscalYear int) (bool, error) {
	var exists bool
	query := "SELECT EXISTS (SELECT 1 FROM corpus_versions WHERE fiscal_year=$1 AND status='active')"
	if err := c.db.QueryRowContext(ctx, query, fiscalYear).Scan(&exists); err != nil {
		return false, fmt.Errorf("query active legal corpus version: %w", err)
	}
	return exists, nil
}
