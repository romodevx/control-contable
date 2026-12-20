// Package webhookauth authenticates RevenueCat webhook requests before the
// router validates their contract or invokes a handler.
package webhookauth

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"
	"unicode"

	"github.com/romodevx/control-contable/backend/adapter/http/httperr"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
)

// HeaderSignature is the RevenueCat webhook signature header.
const HeaderSignature = "X-RevenueCat-Webhook-Signature"

// MaxSignatureLength limits the size of the parsed signature header.
const MaxSignatureLength = 256

// Tolerance is the maximum allowed difference between the signature timestamp
// and the current time.
const Tolerance = 5 * time.Minute

// Failure-log sampling (security review M7 L2): the first LogBurst failures of each
// LogWindow are logged one line each, so the "> 20 in 5 min" alert, which counts
// lines, sees every failure up to its threshold. Past the burst, at most one line per
// LogInterval is written, carrying `suppressed`: the failures not logged since the
// previous line. Summed, 1 + suppressed over the lines accounts for every failure
// (the tail of a flood is reported by the next line). Every request is still refused.
// Each failure reason has its own sampler (FOLLOW-UPS row 128), so a bad-bearer flood
// cannot hide the signature failures of a botched signing-secret rotation. Dashboards
// measuring flood volume use the Cloud Run 401 request count, not these sampled lines.
const (
	LogWindow   = 5 * time.Minute
	LogBurst    = 25
	LogInterval = 10 * time.Second
)

const bearerChallenge = `Bearer realm="control-contable"` //nolint:gosec // G101: an auth challenge, not a credential

const authenticationRequired = "Authentication required."

type bodySHA256Key struct{}

// Config of the authenticator.
type Config struct {
	Bearer           []byte
	PreviousBearer   []byte
	SigningSecret    []byte
	RequireSignature bool
	MaxBodyBytes     int64
	Now              func() time.Time
	Logger           *slog.Logger
}

// Authenticator validates the shared bearer secret and optional HMAC
// signature on each request.
type Authenticator struct {
	bearer           []byte
	previousBearer   []byte
	signingSecret    []byte
	requireSignature bool
	maxBodyBytes     int64
	now              func() time.Time
	logger           *slog.Logger
	failures         [reasonCount]failureSampler
}

// failureReason is a fixed set, so the samplers are a bounded array an attacker cannot grow.
type failureReason int

const (
	reasonBearer failureReason = iota
	reasonBody
	reasonSignatureMalformed
	reasonSignatureStale
	reasonSignatureMismatch
	reasonCount
)

// reasonLabels are the `reason` values logged for each failureReason.
var reasonLabels = [reasonCount]string{
	reasonBearer:             "bearer",
	reasonBody:               "body",
	reasonSignatureMalformed: "signature_malformed",
	reasonSignatureStale:     "signature_stale",
	reasonSignatureMismatch:  "signature_mismatch",
}

// failureSampler decides which authentication failures are logged.
type failureSampler struct {
	mu          sync.Mutex
	windowStart time.Time
	inWindow    int
	lastLine    time.Time
	suppressed  int
}

// admit records one failure at now. It reports whether to log it and, if so, how
// many failures were held back since the previous line.
func (s *failureSampler) admit(now time.Time) (bool, int) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if now.Sub(s.windowStart) >= LogWindow {
		s.windowStart, s.inWindow = now, 0
	}
	s.inWindow++
	if s.inWindow > LogBurst && now.Sub(s.lastLine) < LogInterval {
		s.suppressed++
		return false, 0
	}
	held := s.suppressed
	s.suppressed, s.lastLine = 0, now
	return true, held
}

// Signature is a parsed X-RevenueCat-Webhook-Signature header.
type Signature struct {
	Timestamp int64
	V1        [][]byte
}

// New validates cfg and returns an authenticator that owns copies of its
// secret slices.
func New(cfg Config) (*Authenticator, error) {
	if len(cfg.Bearer) == 0 {
		return nil, errors.New("webhookauth: bearer secret is required")
	}
	if cfg.RequireSignature && len(cfg.SigningSecret) == 0 {
		return nil, errors.New("webhookauth: signing secret is required")
	}
	if cfg.MaxBodyBytes <= 0 {
		return nil, errors.New("webhookauth: max body bytes must be positive")
	}
	if cfg.Now == nil {
		cfg.Now = time.Now
	}
	if cfg.Logger == nil {
		cfg.Logger = slog.New(slog.DiscardHandler)
	}
	return &Authenticator{
		bearer:           append([]byte(nil), cfg.Bearer...),
		previousBearer:   append([]byte(nil), cfg.PreviousBearer...),
		signingSecret:    append([]byte(nil), cfg.SigningSecret...),
		requireSignature: cfg.RequireSignature,
		maxBodyBytes:     cfg.MaxBodyBytes,
		now:              cfg.Now,
		logger:           cfg.Logger,
	}, nil
}

// Authenticate implements router.Authenticator.
func (a *Authenticator) Authenticate(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !a.validBearer(r.Header) {
			a.reject(w, r, reasonBearer)
			return
		}
		body, err := readBody(w, r, a.maxBodyBytes)
		if err != nil {
			if errors.Is(err, errBodyTooLarge) {
				_ = httperr.Write(w, r, apperr.Mapper{}, apperr.New(apperr.CodePayloadTooLarge, "Request body is too large."))
				return
			}
			a.reject(w, r, reasonBody)
			return
		}
		signatureValues := r.Header.Values(HeaderSignature)
		if a.requireSignature || (len(a.signingSecret) > 0 && len(signatureValues) > 0) {
			header := ""
			if len(signatureValues) == 1 {
				header = signatureValues[0]
			}
			if reason, ok := a.verifySignature(header, body); !ok {
				a.reject(w, r, reason)
				return
			}
		}
		r.Body = io.NopCloser(bytes.NewReader(body))
		sum := sha256.Sum256(body)
		next.ServeHTTP(w, r.WithContext(WithBodySHA256(r.Context(), sum)))
	})
}

func (a *Authenticator) validBearer(header http.Header) bool {
	values := header.Values("Authorization")
	value := ""
	if len(values) == 1 {
		value = values[0]
	}
	candidate := value
	schemeMatch := 0
	if scheme, token, found := strings.Cut(value, " "); found && strings.EqualFold(scheme, "Bearer") && !strings.Contains(token, " ") {
		candidate = token
		schemeMatch = 1
	}
	rawCurrent := subtle.ConstantTimeCompare([]byte(value), a.bearer)
	tokenCurrent := subtle.ConstantTimeCompare([]byte(candidate), a.bearer)
	rawPrevious := subtle.ConstantTimeCompare([]byte(value), a.previousBearer)
	tokenPrevious := subtle.ConstantTimeCompare([]byte(candidate), a.previousBearer)
	previousConfigured := 0
	if len(a.previousBearer) > 0 {
		previousConfigured = 1
	}
	matches := rawCurrent | (schemeMatch & tokenCurrent) | (previousConfigured & rawPrevious) | (previousConfigured & schemeMatch & tokenPrevious)
	return len(values) == 1 && matches == 1
}

// verifySignature reports whether the signature authenticates body. reason says why it
// does not and is meaningful only when ok is false.
func (a *Authenticator) verifySignature(header string, body []byte) (reason failureReason, ok bool) {
	signature, timestamp, err := parseSignature(header)
	if err != nil {
		return reasonSignatureMalformed, false
	}
	delta := a.now().Sub(time.Unix(signature.Timestamp, 0))
	if delta > Tolerance || delta < -Tolerance {
		return reasonSignatureStale, false
	}
	want := computeMAC(a.signingSecret, timestamp, body)
	for _, got := range signature.V1 {
		if hmac.Equal(want, got) {
			ok = true
			return reason, ok
		}
	}
	return reasonSignatureMismatch, false
}

func (a *Authenticator) reject(w http.ResponseWriter, r *http.Request, reason failureReason) {
	if logged, suppressed := a.failures[reason].admit(a.now()); logged {
		a.logger.WarnContext(r.Context(), "webhook_auth_failed", slog.String("event", "webhook_auth_failed"),
			slog.String("reason", reasonLabels[reason]), slog.Int("suppressed", suppressed))
	}
	w.Header().Set("WWW-Authenticate", bearerChallenge)
	_ = httperr.Write(w, r, apperr.Mapper{}, apperr.New(apperr.CodeUnauthorized, authenticationRequired))
}

var errBodyTooLarge = errors.New("webhookauth: request body too large")

func readBody(w http.ResponseWriter, r *http.Request, limit int64) ([]byte, error) {
	if r.Body == nil {
		return []byte{}, nil
	}
	limited := http.MaxBytesReader(w, r.Body, limit)
	body, err := io.ReadAll(limited)
	if err == nil {
		return body, nil
	}
	var maxErr *http.MaxBytesError
	if errors.As(err, &maxErr) {
		return nil, errBodyTooLarge
	}
	return nil, err
}

// ParseSignature parses a strict RevenueCat signature header.
func ParseSignature(header string) (Signature, error) {
	signature, _, err := parseSignature(header)
	return signature, err
}

func parseSignature(header string) (Signature, string, error) {
	if len(header) == 0 || len(header) > MaxSignatureLength {
		return Signature{}, "", errors.New("webhookauth: invalid signature length")
	}
	var result Signature
	var timestamp string
	hasTimestamp := false
	parts := strings.Split(header, ",")
	for _, part := range parts {
		key, value, found := strings.Cut(part, "=")
		if !found || key == "" || value == "" || strings.Contains(value, "=") || hasWhitespace(part) {
			return Signature{}, "", errors.New("webhookauth: malformed signature pair")
		}
		switch key {
		case "t":
			if hasTimestamp || !isDecimal(value) || len(value) > 19 {
				return Signature{}, "", errors.New("webhookauth: invalid timestamp")
			}
			parsed, err := strconv.ParseInt(value, 10, 64)
			if err != nil || parsed <= 0 {
				return Signature{}, "", errors.New("webhookauth: invalid timestamp")
			}
			result.Timestamp = parsed
			timestamp = value
			hasTimestamp = true
		case "v1":
			if len(value) != sha256.Size*2 || !isLowerHex(value) {
				return Signature{}, "", errors.New("webhookauth: invalid v1 digest")
			}
			digest, err := hex.DecodeString(value)
			if err != nil {
				return Signature{}, "", fmt.Errorf("webhookauth: decode v1 digest: %w", err)
			}
			result.V1 = append(result.V1, digest)
		default:
			return Signature{}, "", errors.New("webhookauth: unknown signature key")
		}
	}
	if !hasTimestamp || len(result.V1) == 0 {
		return Signature{}, "", errors.New("webhookauth: incomplete signature")
	}
	return result, timestamp, nil
}

func hasWhitespace(value string) bool {
	for _, character := range value {
		if unicode.IsSpace(character) {
			return true
		}
	}
	return false
}

func isDecimal(value string) bool {
	for _, character := range []byte(value) {
		if character < '0' || character > '9' {
			return false
		}
	}
	return true
}

func isLowerHex(value string) bool {
	for _, character := range []byte(value) {
		if (character < '0' || character > '9') && (character < 'a' || character > 'f') {
			return false
		}
	}
	return true
}

func computeMAC(secret []byte, timestamp string, body []byte) []byte {
	mac := hmac.New(sha256.New, secret)
	_, _ = io.WriteString(mac, timestamp+".")
	_, _ = mac.Write(body)
	return mac.Sum(nil)
}

// BodySHA256 returns the digest of the authenticated raw request body stored
// in ctx, if Authenticate admitted the request.
func BodySHA256(ctx context.Context) ([32]byte, bool) {
	sum, ok := ctx.Value(bodySHA256Key{}).([32]byte)
	return sum, ok
}

// WithBodySHA256 puts sum in ctx for downstream handlers and tests.
func WithBodySHA256(ctx context.Context, sum [32]byte) context.Context {
	return context.WithValue(ctx, bodySHA256Key{}, sum)
}
