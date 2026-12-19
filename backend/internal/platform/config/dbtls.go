package config

import (
	"errors"
	"fmt"
	"net/url"
	"slices"
	"strings"
)

// ErrUnverifiedDatabaseTLS reports a database connection string that, outside dev,
// does not authenticate the server's certificate (REL-09 F3, ASVS V12.3.2).
var ErrUnverifiedDatabaseTLS = errors.New("config: database TLS must verify the server (sslmode verify-ca or verify-full)")

// verifiedSSLModes are the libpq sslmode values that check the server certificate.
var verifiedSSLModes = []string{"verify-ca", "verify-full"}

// RequireVerifiedDatabaseTLS refuses, in staging and production, a connection string
// whose sslmode is missing or weaker than verify-ca: encryption without server
// authentication lets anything on the path terminate TLS and read the role password.
// Dev is not checked. name labels the error; the DSN itself never reaches it.
func RequireVerifiedDatabaseTLS(env Environment, name string, dsn Secret) error {
	if env == EnvDev {
		return nil
	}
	if slices.Contains(verifiedSSLModes, sslMode(dsn.Reveal())) {
		return nil
	}
	return fmt.Errorf("%s: %w", name, ErrUnverifiedDatabaseTLS)
}

// sslMode extracts sslmode from a URL (postgres:// or postgresql://) or a keyword/value
// connection string; "" when absent or unparsable.
func sslMode(dsn string) string {
	if strings.HasPrefix(dsn, "postgres://") || strings.HasPrefix(dsn, "postgresql://") {
		u, err := url.Parse(dsn)
		if err != nil {
			return ""
		}
		return u.Query().Get("sslmode")
	}
	for _, field := range strings.Fields(dsn) {
		if key, value, ok := strings.Cut(field, "="); ok && key == "sslmode" {
			return strings.Trim(value, "'")
		}
	}
	return ""
}
