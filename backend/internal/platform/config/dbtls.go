package config

import (
	"crypto/tls"
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5/pgconn"
)

// ErrUnverifiedDatabaseTLS reports a database connection string that, outside dev,
// does not authenticate the server's certificate (REL-09 F3, ASVS V12.3.2).
var ErrUnverifiedDatabaseTLS = errors.New("config: database TLS must verify the server (sslmode verify-full, or verify-ca with sslrootcert)")

// RequireVerifiedDatabaseTLS refuses, in staging and production, a connection string
// that pgx would dial without authenticating the server: encryption without server
// authentication lets anything on the path terminate TLS and read the role password.
// Dev is not checked. name labels the error; the DSN itself never reaches it.
//
// The verdict comes from pgconn.ParseConfig, the parser that will dial the database,
// so it follows pgx exactly: the last of repeated keys wins, PG* environment defaults
// apply, and sslmode=require with an sslrootcert verifies the chain as libpq does.
// verify-ca needs an sslrootcert: it never checks the hostname.
func RequireVerifiedDatabaseTLS(env Environment, name string, dsn Secret) error {
	if env == EnvDev {
		return nil
	}
	if verifiesServer(dsn.Reveal()) {
		return nil
	}
	return fmt.Errorf("%s: %w", name, ErrUnverifiedDatabaseTLS)
}

// verifiesServer reports whether every connection attempt pgx would make for dsn,
// the primary and each fallback (sslmode allow/prefer, extra hosts), uses TLS that
// checks the server certificate. An unparsable DSN does not verify; its parse error
// is dropped because it may echo the connection string.
func verifiesServer(dsn string) bool {
	cfg, err := pgconn.ParseConfig(dsn)
	if err != nil {
		return false
	}
	if !verifiesCertificate(cfg.TLSConfig) {
		return false
	}
	for _, fallback := range cfg.Fallbacks {
		if !verifiesCertificate(fallback.TLSConfig) {
			return false
		}
	}
	return true
}

// verifiesCertificate: pgx leaves the standard verification (chain and hostname) on for
// verify-full. For verify-ca (or require with a root cert) it skips it to run its own
// chain check in VerifyPeerCertificate, which ignores the hostname: with no explicit root
// pool that check trusts every public CA, so any certificate for any name would pass
// (security review PR-2 F1). A nil config is plaintext.
func verifiesCertificate(tc *tls.Config) bool {
	if tc == nil {
		return false
	}
	if tc.InsecureSkipVerify {
		return tc.VerifyPeerCertificate != nil && tc.RootCAs != nil
	}
	return true
}
