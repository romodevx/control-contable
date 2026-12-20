package config_test

import (
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/pem"
	"math/big"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

// staticSecrets answers every secret with the same value.
type staticSecrets string

func (s staticSecrets) Secret(context.Context, string) (config.Secret, error) {
	return config.NewSecret(string(s)), nil
}

// Outside dev the database connection must authenticate the server (REL-09 F3). The
// guard judges the DSN the way pgx will dial it (pgconn.ParseConfig): the last of
// repeated keys wins, PG* environment defaults apply, and every TLS fallback must
// verify the server certificate.
func TestRequireVerifiedDatabaseTLS(t *testing.T) {
	clearPGEnv(t)
	caFile := writeTestCA(t)
	ca := "&sslrootcert=" + caFile
	tests := []struct {
		name    string
		env     config.Environment
		dsn     string
		wantErr bool
	}{
		{name: "dev accepts disable", env: config.EnvDev, dsn: "postgres://u@h/pw?sslmode=disable"},
		{name: "dev accepts no sslmode", env: config.EnvDev, dsn: "postgres://u@h/pw"},
		{name: "staging verify-ca", env: config.EnvStaging, dsn: "postgres://u@h/pw?sslmode=verify-ca" + ca},
		{name: "production verify-full", env: config.EnvProduction, dsn: "postgresql://u@h/pw?sslmode=verify-full"},
		// Security review PR-2 F1: verify-ca checks the chain but not the hostname, and pgx
		// falls back to the system roots without sslrootcert, so any public CA's certificate
		// for any name would pass. It is accepted only with an explicit root certificate.
		{name: "keyword form verify-ca without root cert", env: config.EnvProduction, dsn: "host=h user=u dbname=pw sslmode=verify-ca", wantErr: true},
		{name: "url verify-ca without root cert", env: config.EnvStaging, dsn: "postgres://u@h/pw?sslmode=verify-ca", wantErr: true},
		{name: "keyword form verify-ca with root cert", env: config.EnvProduction, dsn: "host=h user=u dbname=pw sslmode=verify-ca sslrootcert=" + caFile},
		{name: "verify-ca with system roots is verify-full", env: config.EnvProduction, dsn: "postgres://u@h/pw?sslmode=verify-ca&sslrootcert=system"},
		{name: "staging require", env: config.EnvStaging, dsn: "postgres://u@h/pw?sslmode=require", wantErr: true},
		{name: "production prefer", env: config.EnvProduction, dsn: "postgres://u@h/pw?sslmode=prefer", wantErr: true},
		{name: "production allow", env: config.EnvProduction, dsn: "postgres://u@h/pw?sslmode=allow", wantErr: true},
		{name: "production disable", env: config.EnvProduction, dsn: "postgres://u@h/pw?sslmode=disable", wantErr: true},
		{name: "production no sslmode", env: config.EnvProduction, dsn: "postgres://u@h/pw", wantErr: true},
		{name: "keyword form require", env: config.EnvStaging, dsn: "host=h dbname=pw sslmode=require", wantErr: true},
		{name: "keyword form missing", env: config.EnvStaging, dsn: "host=h dbname=pw", wantErr: true},
		{name: "unparsable url", env: config.EnvStaging, dsn: "postgres://u@h/pw?sslmode=%zz", wantErr: true},
		// FOLLOW-UPS row 185: pgx keeps the LAST sslmode; the guard must not read the first.
		{name: "keyword form verify-full then require", env: config.EnvProduction, dsn: "host=h dbname=pw sslmode=verify-full sslmode=require", wantErr: true},
		{name: "keyword form require then verify-full", env: config.EnvProduction, dsn: "host=h dbname=pw sslmode=require sslmode=verify-full"},
		{name: "url verify-full then require", env: config.EnvProduction, dsn: "postgres://u@h/pw?sslmode=verify-full&sslmode=require", wantErr: true},
		{name: "url require then verify-full", env: config.EnvProduction, dsn: "postgres://u@h/pw?sslmode=require&sslmode=verify-full"},
		{name: "keyword form quoted verify-full", env: config.EnvProduction, dsn: "host=h dbname=pw sslmode='verify-full'"},
		{name: "keyword form spaced equals", env: config.EnvProduction, dsn: "host=h dbname=pw sslmode = verify-full"},
		{name: "url ssl=true alias is require", env: config.EnvProduction, dsn: "postgres://u@h/pw?ssl=true", wantErr: true},
		{name: "require with root cert verifies the chain", env: config.EnvProduction, dsn: "postgres://u@h/pw?sslmode=require" + ca},
		{name: "require with system roots is verify-full", env: config.EnvProduction, dsn: "postgres://u@h/pw?sslmode=require&sslrootcert=system"},
		{name: "direct negotiation upgrades prefer to require only", env: config.EnvProduction, dsn: "postgres://u@h/pw?sslnegotiation=direct", wantErr: true},
		{name: "unreadable root cert", env: config.EnvProduction, dsn: "postgres://u@h/pw?sslmode=verify-ca&sslrootcert=" + filepath.Join(t.TempDir(), "absent.pem"), wantErr: true},
		{name: "multi-host verify-full", env: config.EnvProduction, dsn: "postgres://u@h1,h2/pw?sslmode=verify-full"},
		{name: "multi-host prefer", env: config.EnvProduction, dsn: "postgres://u@h1,h2/pw?sslmode=prefer", wantErr: true},
		{name: "invalid sslmode", env: config.EnvProduction, dsn: "host=h dbname=pw sslmode=verify-everything", wantErr: true},
		{name: "empty dsn", env: config.EnvProduction, dsn: "", wantErr: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			err := config.RequireVerifiedDatabaseTLS(tt.env, "DATABASE_URL", config.NewSecret(tt.dsn))

			if !tt.wantErr {
				require.NoError(t, err)
				return
			}
			require.ErrorIs(t, err, config.ErrUnverifiedDatabaseTLS)
			assert.ErrorContains(t, err, "DATABASE_URL")
			assert.NotContains(t, err.Error(), "pw", "the DSN never reaches the error")
		})
	}
}

// PGSSLMODE is a default pgx applies when the DSN names no sslmode, so the guard honours
// it; an explicit sslmode in the DSN still wins over it.
func TestRequireVerifiedDatabaseTLS_environmentDefaults(t *testing.T) {
	clearPGEnv(t)
	t.Setenv("PGSSLMODE", "verify-full")
	require.NoError(t, config.RequireVerifiedDatabaseTLS(config.EnvProduction, "DATABASE_URL", config.NewSecret("postgres://u@h/pw")))
	require.ErrorIs(t, config.RequireVerifiedDatabaseTLS(config.EnvProduction, "DATABASE_URL", config.NewSecret("postgres://u@h/pw?sslmode=require")), config.ErrUnverifiedDatabaseTLS)

	t.Setenv("PGSSLMODE", "require")
	require.ErrorIs(t, config.RequireVerifiedDatabaseTLS(config.EnvProduction, "DATABASE_URL", config.NewSecret("postgres://u@h/pw")), config.ErrUnverifiedDatabaseTLS)
}

// clearPGEnv blanks the libpq environment defaults pgconn.ParseConfig reads, so a
// developer's shell cannot change the verdicts.
func clearPGEnv(t *testing.T) {
	t.Helper()
	for _, name := range []string{"PGSSLMODE", "PGSSLROOTCERT", "PGSSLCERT", "PGSSLKEY", "PGSSLNEGOTIATION", "PGSERVICE", "PGSERVICEFILE", "PGHOST", "PGSSLSNI"} {
		t.Setenv(name, "")
	}
}

// writeTestCA writes a throwaway self-signed CA certificate generated at runtime and
// returns its path (pgx reads sslrootcert while parsing).
func writeTestCA(t *testing.T) string {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	require.NoError(t, err)
	tmpl := &x509.Certificate{
		SerialNumber:          big.NewInt(1),
		Subject:               pkix.Name{CommonName: "dbtls-test-ca"},
		NotBefore:             time.Unix(0, 0),
		NotAfter:              time.Unix(0, 0).Add(24 * time.Hour),
		IsCA:                  true,
		BasicConstraintsValid: true,
		KeyUsage:              x509.KeyUsageCertSign,
	}
	der, err := x509.CreateCertificate(rand.Reader, tmpl, tmpl, &key.PublicKey, key)
	require.NoError(t, err)
	path := filepath.Join(t.TempDir(), "server-ca.pem")
	require.NoError(t, os.WriteFile(path, pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der}), 0o600))
	return path
}

// The API and worker loaders apply the guard to DATABASE_URL.
func TestLoaders_refuseUnverifiedDatabaseTLSOutsideDev(t *testing.T) {
	weak := staticSecrets("postgres://u@h/pw?sslmode=require")
	env := lookupFrom(map[string]string{"APP_ENV": "staging", "TRUSTED_PROXY_HOPS": "1"})

	_, err := config.Load(context.Background(), env, weak)
	require.ErrorIs(t, err, config.ErrUnverifiedDatabaseTLS)

	_, err = config.LoadWorker(context.Background(), env, weak)
	require.ErrorIs(t, err, config.ErrUnverifiedDatabaseTLS)
}
