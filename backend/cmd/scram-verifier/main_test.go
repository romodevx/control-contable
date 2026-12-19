package main

import (
	"bytes"
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"regexp"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Known answer computed by PostgreSQL 18 itself (CREATE ROLE ... PASSWORD 'pencil',
// then pg_authid.rolpassword): the same password, salt and iteration count must
// give the exact verifier the server would store.
func TestVerifier_matchesPostgreSQL(t *testing.T) {
	salt, err := base64.StdEncoding.DecodeString("wynvFigF7Qh9O4ADtFPd+Q==")
	require.NoError(t, err)

	got, err := verifier([]byte("pencil"), salt, iterations)
	require.NoError(t, err)

	assert.Equal(t,
		"SCRAM-SHA-256$4096:wynvFigF7Qh9O4ADtFPd+Q==$fC2TZ00TwkPIwOViYxu3/h6xblqvE3zrpAwPUR9s21U=:OYjM1B9mkBvhPbACLN8dSHeFABW/5IWobR66FAiG3Z0=",
		got)
}

var verifierShape = regexp.MustCompile(`^SCRAM-SHA-256\$4096:[A-Za-z0-9+/]{22}==\$[A-Za-z0-9+/]{43}=:[A-Za-z0-9+/]{43}=$`)

func TestRun_printsAFreshVerifierAndNeverThePassword(t *testing.T) {
	password := randomPassword(t) // generated at runtime: no secret-like fixture in a public repo
	var first, second bytes.Buffer

	require.NoError(t, run(strings.NewReader(password+"\n"), &first))
	require.NoError(t, run(strings.NewReader(password), &second))

	assert.Regexp(t, verifierShape, strings.TrimSpace(first.String()))
	assert.NotContains(t, first.String(), password)
	assert.NotEqual(t, first.String(), second.String(), "a random salt per call")
}

func TestRun_refusesAnEmptyOrShortPassword(t *testing.T) {
	for _, in := range []string{"", "\n", "short"} {
		err := run(strings.NewReader(in), &bytes.Buffer{})
		require.ErrorIs(t, err, errWeakPassword, "input %q", in)
	}
}

func randomPassword(t *testing.T) string {
	t.Helper()
	b := make([]byte, 24)
	_, err := rand.Read(b)
	require.NoError(t, err)
	return hex.EncodeToString(b)
}
