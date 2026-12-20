package ownerdb_test

import (
	"bytes"
	"net/url"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/cmd/internal/ownerdb"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

func lookupFrom(env map[string]string) config.Lookup {
	return func(key string) (string, bool) {
		v, ok := env[key]
		return v, ok
	}
}

// verifiedURL passes the TLS guard; sql.Open never dials, so nothing reaches the network.
const verifiedURL = "postgres://cc_owner@db.internal.invalid/control_contable?sslmode=verify-full&connect_timeout=1"

func TestOpen_productionGuard(t *testing.T) {
	tests := []struct {
		name        string
		env         string
		access      ownerdb.Access
		confirmed   bool
		wantRefused bool
	}{
		{name: "production write refused without confirmation", env: "production", access: ownerdb.Write, wantRefused: true},
		{name: "staging write refused without confirmation", env: "staging", access: ownerdb.Write, wantRefused: true},
		{name: "production write allowed with confirmation", env: "production", access: ownerdb.Write, confirmed: true},
		{name: "staging write allowed with confirmation", env: "staging", access: ownerdb.Write, confirmed: true},
		{name: "production read allowed without confirmation", env: "production", access: ownerdb.Read},
		{name: "staging read allowed without confirmation", env: "staging", access: ownerdb.Read},
		{name: "dev write unaffected", env: "dev", access: ownerdb.Write},
		{name: "dev read unaffected", env: "dev", access: ownerdb.Read},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			lookup := lookupFrom(map[string]string{"APP_ENV": tt.env, ownerdb.SecretName: verifiedURL})
			var out bytes.Buffer

			db, err := ownerdb.Open(t.Context(), lookup, tt.access, tt.confirmed, &out)

			if tt.wantRefused {
				require.ErrorIs(t, err, ownerdb.ErrWriteNeedsConfirmation)
				assert.Contains(t, err.Error(), "-confirm-production")
				assert.Nil(t, db)
				return
			}
			require.NoError(t, err)
			require.NoError(t, db.Close())
		})
	}
}

// A write prints its target before anything is written, so an operator sees a
// staging/production DSN mix-up; the credentials never reach the output.
func TestOpen_writePrintsTargetWithoutCredentials(t *testing.T) {
	// Built at run time so no credential-shaped literal sits in the repository.
	dsn := url.URL{Scheme: "postgres", User: url.UserPassword("cc_owner", "x"), Host: "db.internal.invalid:5432",
		Path: "/control_contable", RawQuery: "sslmode=verify-full"}
	lookup := lookupFrom(map[string]string{"APP_ENV": "production", ownerdb.SecretName: dsn.String()})
	var out bytes.Buffer

	db, err := ownerdb.Open(t.Context(), lookup, ownerdb.Write, true, &out)

	require.NoError(t, err)
	require.NoError(t, db.Close())
	assert.Equal(t, "target: db.internal.invalid:5432/control_contable (APP_ENV=production)\n", out.String())
	assert.NotContains(t, out.String(), "cc_owner")
}

func TestOpen_readPrintsNothing(t *testing.T) {
	lookup := lookupFrom(map[string]string{"APP_ENV": "production", ownerdb.SecretName: verifiedURL})
	var out bytes.Buffer

	db, err := ownerdb.Open(t.Context(), lookup, ownerdb.Read, false, &out)

	require.NoError(t, err)
	require.NoError(t, db.Close())
	assert.Empty(t, out.String())
}

func TestOpen_requiresAppEnv(t *testing.T) {
	_, err := ownerdb.Open(t.Context(), lookupFrom(map[string]string{ownerdb.SecretName: verifiedURL}), ownerdb.Read, false, &bytes.Buffer{})

	require.ErrorContains(t, err, "APP_ENV is required")
}

func TestOpen_requiresTheOwnerSecret(t *testing.T) {
	_, err := ownerdb.Open(t.Context(), lookupFrom(map[string]string{"APP_ENV": "dev"}), ownerdb.Read, false, &bytes.Buffer{})

	require.ErrorContains(t, err, ownerdb.SecretName)
}

// REL-09 F3, same as cmd/migrate: outside dev the owner connection verifies the server.
func TestOpen_refusesUnverifiedTLSOutsideDev(t *testing.T) {
	lookup := lookupFrom(map[string]string{
		"APP_ENV": "staging", ownerdb.SecretName: "postgres://cc_owner@db.internal.invalid/db?sslmode=require",
	})

	_, err := ownerdb.Open(t.Context(), lookup, ownerdb.Read, false, &bytes.Buffer{})

	require.ErrorIs(t, err, config.ErrUnverifiedDatabaseTLS)
}
