// Package sources contains pure validation rules shared by ingestion, loading and refs.
package sources

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"net/url"
	"regexp"
	"strings"
	"time"
)

var (
	documentCodePattern = regexp.MustCompile(`^[A-Z][A-Z0-9_]{0,31}$`)
	passageKeyPattern   = regexp.MustCompile(`^[A-Z][A-Z0-9_]*:[^[:space:]]+$`)
	allowedHosts        = map[string]struct{}{
		"sat.gob.mx": {}, "www.sat.gob.mx": {}, "omawww.sat.gob.mx": {},
		"dof.gob.mx": {}, "www.dof.gob.mx": {},
		"diputados.gob.mx": {}, "www.diputados.gob.mx": {},
	}
)

// Document contains pinned source metadata needed to validate an official document.
type Document struct {
	Code, Publisher, URL, SHA256, DOFDate, EffectiveFrom string
}

// AllowedDocumentCode reports whether a code belongs to the initial official corpus.
func AllowedDocumentCode(code string) bool {
	switch code {
	case "LISR", "LIVA", "CFF", "RLISR", "RLIVA", "RCFF", "RMF", "RMF_ANEXO_3", "RMF_ANEXO_7":
		return true
	default:
		return false
	}
}

// OfficialHosts returns a copy of the exact host allow-list for the HTTP adapter.
func OfficialHosts() map[string]struct{} {
	hosts := make(map[string]struct{}, len(allowedHosts))
	for host := range allowedHosts {
		hosts[host] = struct{}{}
	}
	return hosts
}

// ValidateDocumentCode checks the safe uppercase identifier used in dataset filenames.
func ValidateDocumentCode(code string) error {
	if !documentCodePattern.MatchString(code) {
		return fmt.Errorf("invalid document code %q", code)
	}
	return nil
}

// ValidatePassageKey checks the exact key format used by JSONL, refs and the database.
func ValidatePassageKey(key string) error {
	if !passageKeyPattern.MatchString(key) {
		return fmt.Errorf("invalid passage key %q", key)
	}
	return nil
}

// ValidateDocument enforces the metadata contract shared by ingest and load.
func ValidateDocument(document Document) error {
	if !AllowedDocumentCode(document.Code) {
		return fmt.Errorf("invalid document code %q", document.Code)
	}
	if strings.TrimSpace(document.Publisher) == "" {
		return errors.New("publisher is required")
	}
	if _, err := time.Parse("2006-01-02", document.DOFDate); err != nil {
		return fmt.Errorf("invalid DOF date %q", document.DOFDate)
	}
	if _, err := time.Parse("2006-01-02", document.EffectiveFrom); err != nil {
		return fmt.Errorf("invalid effective date %q", document.EffectiveFrom)
	}
	if len(document.SHA256) != 64 {
		return errors.New("pinned sha256 must contain 64 lowercase hexadecimal characters")
	}
	if _, err := hex.DecodeString(document.SHA256); err != nil || strings.ToLower(document.SHA256) != document.SHA256 {
		return errors.New("pinned sha256 must contain 64 lowercase hexadecimal characters")
	}
	return ValidateOfficialURL(document.URL)
}

// ValidateOfficialURL accepts HTTPS URLs on the exact official host allow-list.
func ValidateOfficialURL(raw string) error {
	return ValidateOfficialURLWithHosts(raw, allowedHosts)
}

// ValidateOfficialURLWithHosts validates a URL against an explicit host set.
func ValidateOfficialURLWithHosts(raw string, hosts map[string]struct{}) error {
	u, err := url.Parse(raw)
	if err != nil || u.Scheme != "https" || u.User != nil || u.Hostname() == "" {
		return fmt.Errorf("official URL must be HTTPS: %q", raw)
	}
	host := strings.ToLower(strings.TrimSuffix(u.Hostname(), "."))
	if _, ok := hosts[host]; !ok {
		return fmt.Errorf("official host %q is not allow-listed", host)
	}
	if u.Port() != "" && u.Port() != "443" {
		return fmt.Errorf("official URL uses unapproved port %q", u.Port())
	}
	return nil
}

// TextSHA256 returns the lowercase hash used by Go and the corpus_passages constraint.
func TextSHA256(text string) string {
	h := sha256.Sum256([]byte(text))
	return hex.EncodeToString(h[:])
}
