// Command scram-verifier reads a database role password on stdin and prints its
// PostgreSQL SCRAM-SHA-256 verifier (the pg_authid.rolpassword form). The role
// bootstrap of a shared environment (infra/gcp/db/bootstrap-roles.sql) sends this
// verifier instead of the password, so a logged or echoed statement never carries
// the secret (REL-09 F2). Stdlib only; the password never reaches stdout or argv.
//
//	printf '%s' "$CC_APP_PASSWORD" | go run ./cmd/scram-verifier
package main

import (
	"bufio"
	"crypto/hmac"
	"crypto/pbkdf2"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"fmt"
	"io"
	"os"
	"strings"
)

const (
	// iterations is PostgreSQL's default scram_iterations.
	iterations = 4096
	saltBytes  = 16
	keyBytes   = sha256.Size
	// minPasswordBytes rejects anything shorter than the runbook's generated
	// passwords (openssl rand -hex 24 = 48 characters) by a wide margin.
	minPasswordBytes = 24
)

var errWeakPassword = fmt.Errorf("scram-verifier: password on stdin must be at least %d bytes", minPasswordBytes)

func main() {
	if err := run(os.Stdin, os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(in io.Reader, out io.Writer) error {
	line, err := bufio.NewReader(in).ReadString('\n')
	if err != nil && !errors.Is(err, io.EOF) {
		return fmt.Errorf("scram-verifier: read stdin: %w", err)
	}
	password := strings.TrimRight(line, "\r\n")
	if len(password) < minPasswordBytes {
		return errWeakPassword
	}
	salt := make([]byte, saltBytes)
	if _, err := rand.Read(salt); err != nil {
		return fmt.Errorf("scram-verifier: salt: %w", err)
	}
	v, err := verifier([]byte(password), salt, iterations)
	if err != nil {
		return err
	}
	_, err = fmt.Fprintln(out, v)
	return err
}

// verifier computes SCRAM-SHA-256$<iter>:<salt>$<StoredKey>:<ServerKey> (RFC 5802,
// RFC 7677) exactly as PostgreSQL stores it.
func verifier(password, salt []byte, iter int) (string, error) {
	salted, err := pbkdf2.Key(sha256.New, string(password), salt, iter, keyBytes)
	if err != nil {
		return "", fmt.Errorf("scram-verifier: pbkdf2: %w", err)
	}
	clientKey := mac(salted, "Client Key")
	storedKey := sha256.Sum256(clientKey)
	serverKey := mac(salted, "Server Key")
	b64 := base64.StdEncoding.EncodeToString
	return fmt.Sprintf("SCRAM-SHA-256$%d:%s$%s:%s", iter, b64(salt), b64(storedKey[:]), b64(serverKey)), nil
}

func mac(key []byte, msg string) []byte {
	h := hmac.New(sha256.New, key)
	h.Write([]byte(msg))
	return h.Sum(nil)
}
