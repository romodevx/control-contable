package config_test

import (
	"context"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

// staticSecrets answers every secret with the same value.
type staticSecrets string

func (s staticSecrets) Secret(context.Context, string) (config.Secret, error) {
	return config.NewSecret(string(s)), nil
}

// Outside dev the database connection must authenticate the server (REL-09 F3): only
// sslmode verify-ca or verify-full is accepted, in URL or keyword/value form.
func TestRequireVerifiedDatabaseTLS(t *testing.T) {
	const ca = "&sslrootcert=/secrets/db-ca/server-ca.pem"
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
		{name: "keyword form verify-ca", env: config.EnvProduction, dsn: "host=h user=u dbname=pw sslmode=verify-ca"},
		{name: "staging require", env: config.EnvStaging, dsn: "postgres://u@h/pw?sslmode=require", wantErr: true},
		{name: "production prefer", env: config.EnvProduction, dsn: "postgres://u@h/pw?sslmode=prefer", wantErr: true},
		{name: "production allow", env: config.EnvProduction, dsn: "postgres://u@h/pw?sslmode=allow", wantErr: true},
		{name: "production disable", env: config.EnvProduction, dsn: "postgres://u@h/pw?sslmode=disable", wantErr: true},
		{name: "production no sslmode", env: config.EnvProduction, dsn: "postgres://u@h/pw", wantErr: true},
		{name: "keyword form require", env: config.EnvStaging, dsn: "host=h dbname=pw sslmode=require", wantErr: true},
		{name: "keyword form missing", env: config.EnvStaging, dsn: "host=h dbname=pw", wantErr: true},
		{name: "unparsable url", env: config.EnvStaging, dsn: "postgres://u@h/pw?sslmode=%zz", wantErr: true},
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

// The API and worker loaders apply the guard to DATABASE_URL.
func TestLoaders_refuseUnverifiedDatabaseTLSOutsideDev(t *testing.T) {
	weak := staticSecrets("postgres://u@h/pw?sslmode=require")
	env := lookupFrom(map[string]string{"APP_ENV": "staging", "TRUSTED_PROXY_HOPS": "1"})

	_, err := config.Load(context.Background(), env, weak)
	require.ErrorIs(t, err, config.ErrUnverifiedDatabaseTLS)

	_, err = config.LoadWorker(context.Background(), env, weak)
	require.ErrorIs(t, err, config.ErrUnverifiedDatabaseTLS)
}
