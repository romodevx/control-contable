// Package pgdb is the PostgreSQL adapter of the platform (ADR-0001): the
// connection pool (pgx v5 through database/sql), the TxManager that implements
// the tx.Manager port with GORM on that same pool, and the readiness Pinger
// behind /healthz.
//
// Repositories in a module's infra/ obtain the transaction of the running unit
// of work with Conn(ctx). Outside a unit of work Conn fails with
// ErrNoTransaction, so no query can ever run without the RLS context.
//
// Use cases never import this package (archtest rule usecase-platform-adapter);
// they depend on internal/platform/tx and cmd/ wires the TxManager in.
package pgdb

import (
	"database/sql"
	"errors"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/stdlib"
)

// Pool defaults for one API or worker instance. Cloud SQL's smallest tiers
// allow about 25 connections; two instances of each binary stay inside that.
const (
	DefaultMaxOpenConns    = 10
	DefaultMaxIdleConns    = 5
	DefaultConnMaxLifetime = 30 * time.Minute
	DefaultConnMaxIdleTime = 5 * time.Minute
)

// ErrInvalidDSN reports a connection string that cannot be parsed. The cause is
// left out on purpose: parse errors quote the string, password included.
var ErrInvalidDSN = errors.New("pgdb: database url is not a valid PostgreSQL connection string")

// PoolOption customizes Open.
type PoolOption func(*poolSettings)

// poolSettings are what the options adjust before the pool is built.
type poolSettings struct {
	maxOpen int
	runtime map[string]string
}

// WithMaxOpenConns overrides DefaultMaxOpenConns.
func WithMaxOpenConns(n int) PoolOption {
	return func(s *poolSettings) { s.maxOpen = n }
}

// WithStatementTimeout sets statement_timeout on every connection of the pool,
// so no statement (a lock wait included) runs longer than d. Whole
// milliseconds, the server's unit.
func WithStatementTimeout(d time.Duration) PoolOption {
	return func(s *poolSettings) { s.runtime["statement_timeout"] = strconv.FormatInt(d.Milliseconds(), 10) }
}

// Open parses dsn and returns a pgx-backed pool. It does not connect: a
// database that is down at boot makes /healthz report "degraded" instead of
// keeping the process from starting.
func Open(dsn string, opts ...PoolOption) (*sql.DB, error) {
	cfg, settings, err := connConfig(dsn, opts)
	if err != nil {
		return nil, err
	}
	db := stdlib.OpenDB(*cfg)
	db.SetMaxOpenConns(settings.maxOpen)
	db.SetMaxIdleConns(DefaultMaxIdleConns)
	db.SetConnMaxLifetime(DefaultConnMaxLifetime)
	db.SetConnMaxIdleTime(DefaultConnMaxIdleTime)
	return db, nil
}

// connConfig parses dsn and applies opts.
func connConfig(dsn string, opts []PoolOption) (*pgx.ConnConfig, poolSettings, error) {
	if dsn == "" {
		return nil, poolSettings{}, ErrInvalidDSN
	}
	cfg, err := pgx.ParseConfig(dsn)
	if err != nil {
		return nil, poolSettings{}, ErrInvalidDSN
	}
	if cfg.RuntimeParams == nil {
		cfg.RuntimeParams = map[string]string{}
	}
	settings := poolSettings{maxOpen: DefaultMaxOpenConns, runtime: cfg.RuntimeParams}
	for _, opt := range opts {
		opt(&settings)
	}
	return cfg, settings, nil
}
