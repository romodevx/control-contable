package webhookauth_test

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/requestid"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/adapter/http/webhookauth"
)

func TestParseSignature(t *testing.T) {
	digest := strings.Repeat("a", sha256.Size*2)
	cases := []struct {
		name   string
		header string
		valid  bool
	}{
		{"single v1", "t=1,v1=" + digest, true},
		{"several v1 with one valid", "t=1,v1=" + strings.Repeat("b", 64) + ",v1=" + digest, true},
		{"v1 before t", "v1=" + digest + ",t=1", true},
		{"two t", "t=1,t=2,v1=" + digest, false},
		{"unknown key", "t=1,v2=" + digest, false},
		{"empty value", "t=1,v1=", false},
		{"trailing comma", "t=1,v1=" + digest + ",", false},
		{"uppercase hex", "t=1,v1=" + strings.Repeat("A", 64), false},
		{"63 hex chars", "t=1,v1=" + strings.Repeat("a", 63), false},
		{"65 hex chars", "t=1,v1=" + strings.Repeat("a", 65), false},
		{"257 char header", strings.Repeat("x", webhookauth.MaxSignatureLength+1), false},
		{"non-digit t", "t=+1,v1=" + digest, false},
		{"whitespace", "t=1, v1=" + digest, false},
		{"missing t", "v1=" + digest, false},
		{"missing v1", "t=1", false},
		{"t empty", "t=", false},
		{"empty key", "=x", false},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got, err := webhookauth.ParseSignature(tc.header)
			if tc.valid {
				require.NoError(t, err)
				assert.Equal(t, int64(1), got.Timestamp)
				assert.NotEmpty(t, got.V1)
				return
			}
			assert.Error(t, err)
		})
	}
}

func TestNewValidation(t *testing.T) {
	base := webhookauth.Config{Bearer: randomBytes(t, 32), MaxBodyBytes: 1024}
	cases := []struct {
		name string
		edit func(*webhookauth.Config)
	}{
		{"empty bearer", func(c *webhookauth.Config) { c.Bearer = nil }},
		{"required signature without secret", func(c *webhookauth.Config) { c.RequireSignature = true }},
		{"zero body limit", func(c *webhookauth.Config) { c.MaxBodyBytes = 0 }},
		{"negative body limit", func(c *webhookauth.Config) { c.MaxBodyBytes = -1 }},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			cfg := base
			tc.edit(&cfg)
			_, err := webhookauth.New(cfg)
			assert.Error(t, err)
		})
	}
}

func TestAuthenticate(t *testing.T) {
	const nowUnix = int64(1_800_000_000)
	now := time.Unix(nowUnix, 0)
	body := []byte(`{"event":"renewal"}`)
	bearer := randomBytes(t, 32)
	previous := randomBytes(t, 32)
	signing := randomBytes(t, 32)
	otherSigning := randomBytes(t, 32)
	cases := []struct {
		name       string
		configure  func(*http.Request, *webhookauth.Config)
		wantStatus int
		wantNext   bool
	}{
		{"valid bearer and signature", signedRequest(nowUnix, body, bearer), http.StatusNoContent, true},
		{"previous bearer", func(r *http.Request, c *webhookauth.Config) {
			signedRequest(nowUnix, body, bearer)(r, c)
			c.PreviousBearer = previous
			r.Header.Set("Authorization", "Bearer "+string(previous))
		}, http.StatusNoContent, true},
		{"wrong bearer", func(r *http.Request, c *webhookauth.Config) {
			signedRequest(nowUnix, body, bearer)(r, c)
			r.Header.Set("Authorization", "Bearer "+string(randomBytes(t, 32)))
		}, http.StatusUnauthorized, false},
		{"missing authorization", func(r *http.Request, c *webhookauth.Config) {
			signedRequest(nowUnix, body, bearer)(r, c)
			r.Header.Del("Authorization")
		}, http.StatusUnauthorized, false},
		{"empty authorization", func(r *http.Request, c *webhookauth.Config) {
			signedRequest(nowUnix, body, bearer)(r, c)
			r.Header.Set("Authorization", "")
		}, http.StatusUnauthorized, false},
		{"two authorization values", func(r *http.Request, c *webhookauth.Config) {
			signedRequest(nowUnix, body, bearer)(r, c)
			r.Header.Add("Authorization", "Bearer "+string(bearer))
		}, http.StatusUnauthorized, false},
		{"raw bearer value", func(r *http.Request, c *webhookauth.Config) {
			signedRequest(nowUnix, body, bearer)(r, c)
			r.Header.Set("Authorization", string(bearer))
		}, http.StatusNoContent, true},
		{"signature missing", func(r *http.Request, c *webhookauth.Config) {
			signedRequest(nowUnix, body, bearer)(r, c)
			r.Header.Del(webhookauth.HeaderSignature)
		}, http.StatusUnauthorized, false},
		{"stale past", signedRequest(nowUnix-6*60, body, bearer), http.StatusUnauthorized, false},
		{"stale future", signedRequest(nowUnix+6*60, body, bearer), http.StatusUnauthorized, false},
		{"past boundary", signedRequest(nowUnix-5*60, body, bearer), http.StatusNoContent, true},
		{"future boundary", signedRequest(nowUnix+5*60, body, bearer), http.StatusNoContent, true},
		{"tampered body", func(r *http.Request, c *webhookauth.Config) {
			signedRequest(nowUnix, body, bearer)(r, c)
			r.Body = io.NopCloser(bytes.NewReader([]byte("tampered")))
		}, http.StatusUnauthorized, false},
		{"different signing secret", func(r *http.Request, c *webhookauth.Config) {
			signedRequest(nowUnix, body, bearer)(r, c)
			c.SigningSecret = otherSigning
		}, http.StatusUnauthorized, false},
		{"body too large", func(r *http.Request, c *webhookauth.Config) {
			largeBody := append(bytes.Clone(body), bytes.Repeat([]byte("x"), 20)...)
			r.Body = io.NopCloser(bytes.NewReader(largeBody))
			signedRequest(nowUnix, largeBody, bearer)(r, c)
			c.MaxBodyBytes = int64(len(body))
		}, http.StatusRequestEntityTooLarge, false},
		{"signature optional absent", func(r *http.Request, c *webhookauth.Config) {
			signedRequest(nowUnix, body, bearer)(r, c)
			c.RequireSignature = false
			r.Header.Del(webhookauth.HeaderSignature)
		}, http.StatusNoContent, true},
		{"optional signature present verified", func(r *http.Request, c *webhookauth.Config) {
			signedRequest(nowUnix, body, bearer)(r, c)
			c.RequireSignature = false
			r.Header.Set(webhookauth.HeaderSignature, "t=1,v1="+strings.Repeat("a", 64))
		}, http.StatusUnauthorized, false},
	}
	var unauthorizedBodies [][]byte
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			cfg := webhookauth.Config{Bearer: bearer, SigningSecret: signing, RequireSignature: true, MaxBodyBytes: 1024, Now: func() time.Time { return now }}
			req := httptest.NewRequest(http.MethodPost, "/webhook", bytes.NewReader(body))
			req = req.WithContext(requestid.With(req.Context(), "fixed-request-id"))
			tc.configure(req, &cfg)
			auth, err := webhookauth.New(cfg)
			require.NoError(t, err)
			called := false
			next := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				called = true
				gotBody, readErr := io.ReadAll(r.Body)
				assert.NoError(t, readErr)
				assert.Equal(t, body, gotBody)
				wantDigest := sha256.Sum256(body)
				gotDigest, ok := webhookauth.BodySHA256(r.Context())
				assert.True(t, ok)
				assert.Equal(t, wantDigest, gotDigest)
				w.WriteHeader(http.StatusNoContent)
			})
			rec := httptest.NewRecorder()
			auth.Authenticate(next).ServeHTTP(rec, req)
			assert.Equal(t, tc.wantStatus, rec.Code)
			assert.Equal(t, tc.wantNext, called)
			if tc.wantStatus == http.StatusUnauthorized {
				assert.Equal(t, `Bearer realm="control-contable"`, rec.Header().Get("WWW-Authenticate"))
				unauthorizedBodies = append(unauthorizedBodies, bytes.Clone(rec.Body.Bytes()))
			}
			if tc.wantStatus == http.StatusRequestEntityTooLarge {
				assert.Contains(t, rec.Body.String(), "payload_too_large")
			}
		})
	}
	for _, got := range unauthorizedBodies[1:] {
		assert.Equal(t, unauthorizedBodies[0], got)
	}
}

func TestAuthenticateLogsDoNotContainSecrets(t *testing.T) {
	bearer := randomBytes(t, 32)
	signing := randomBytes(t, 32)
	body := randomBytes(t, 48)
	now := time.Unix(1_800_000_000, 0)
	cases := []struct {
		name string
		edit func(*http.Request)
	}{
		{"bearer", func(r *http.Request) { r.Header.Set("Authorization", "Bearer "+string(randomBytes(t, 32))) }},
		{"signature malformed", func(r *http.Request) { r.Header.Set(webhookauth.HeaderSignature, "t=bad,v1="+strings.Repeat("a", 64)) }},
		{"signature stale", func(r *http.Request) {
			r.Header.Set(webhookauth.HeaderSignature, signature(signing, now.Unix()-360, body))
		}},
		{"signature mismatch", func(r *http.Request) {
			r.Header.Set(webhookauth.HeaderSignature, signature(randomBytes(t, 32), now.Unix(), body))
		}},
		{"signature missing", func(r *http.Request) { r.Header.Del(webhookauth.HeaderSignature) }},
		{"body read error", func(r *http.Request) { r.Body = failingBody{} }},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			var logs bytes.Buffer
			logger := slog.New(slog.NewTextHandler(&logs, &slog.HandlerOptions{Level: slog.LevelDebug}))
			cfg := webhookauth.Config{Bearer: bearer, SigningSecret: signing, RequireSignature: true, MaxBodyBytes: 1024, Now: func() time.Time { return now }, Logger: logger}
			auth, err := webhookauth.New(cfg)
			require.NoError(t, err)
			req := httptest.NewRequest(http.MethodPost, "/webhook", bytes.NewReader(body))
			req.Header.Set("Authorization", "Bearer "+string(bearer))
			req.Header.Set(webhookauth.HeaderSignature, signature(signing, now.Unix(), body))
			tc.edit(req)
			got := httptest.NewRecorder()
			auth.Authenticate(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {})).ServeHTTP(got, req)
			require.Equal(t, http.StatusUnauthorized, got.Code)
			for _, secret := range [][]byte{bearer, signing, body} {
				assert.NotContains(t, logs.String(), string(secret))
			}
			if _, digest, found := strings.Cut(req.Header.Get(webhookauth.HeaderSignature), "v1="); found {
				assert.NotContains(t, logs.String(), digest)
			}
		})
	}
}

type failingBody struct{}

func (failingBody) Read([]byte) (int, error) { return 0, assert.AnError }
func (failingBody) Close() error             { return nil }

func TestBodySHA256(t *testing.T) {
	ctx := context.Background()
	_, ok := webhookauth.BodySHA256(ctx)
	assert.False(t, ok)
	sum := sha256.Sum256([]byte("sample"))
	got, found := webhookauth.BodySHA256(webhookauth.WithBodySHA256(ctx, sum))
	assert.True(t, found)
	assert.Equal(t, sum, got)
}

func signedRequest(timestamp int64, body, bearer []byte) func(*http.Request, *webhookauth.Config) {
	return func(r *http.Request, c *webhookauth.Config) {
		r.Header.Set("Authorization", "Bearer "+string(bearer))
		r.Header.Set(webhookauth.HeaderSignature, signature(c.SigningSecret, timestamp, body))
	}
}

func signature(secret []byte, timestamp int64, body []byte) string {
	mac := hmac.New(sha256.New, secret)
	_, _ = fmt.Fprintf(mac, "%d.", timestamp)
	_, _ = mac.Write(body)
	return fmt.Sprintf("t=%d,v1=%s", timestamp, hex.EncodeToString(mac.Sum(nil)))
}

func randomBytes(t *testing.T, size int) []byte {
	t.Helper()
	value := make([]byte, size)
	_, err := rand.Read(value)
	require.NoError(t, err)
	return []byte(hex.EncodeToString(value))
}
