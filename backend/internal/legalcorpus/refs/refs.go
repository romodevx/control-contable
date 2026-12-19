// Package refs generates and validates article-level references for catalog rules.
package refs

import (
	"context"
	"database/sql"
	"embed"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"regexp"
	"strconv"
	"strings"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/ingest"
)

const (
	// SourceDescription identifies the exact catalog field that produced each key.
	SourceDescription = "catalog legal_basis (needs_cpa_review)"
	// Confidence remains low until the CPA reviews the article mapping.
	Confidence = "low"
)

var (
	//go:embed rule_refs.json
	seedFile       embed.FS
	articlePattern = regexp.MustCompile(`^([0-9]+(?:-[A-Z])?)(?:\s+fr\.?\s+[IVX]+)?(?:\s*\([^)]*\))?$`)
	rangePattern   = regexp.MustCompile(`^([0-9]+(?:-[A-Z])?)\s*(?:a\s*|-\s*)([0-9]+(?:-[A-Z])?)$`)
	passagePattern = regexp.MustCompile(`^[A-Z][A-Z0-9_]*:[^\s:]+(?::[^\s:]+)*$`)
)

// Entry is one catalog rule and the article-level keys transcribed from its basis.
type Entry struct {
	RegimeCode string   `json:"regime_code"`
	PersonType string   `json:"person_type"`
	Category   string   `json:"category_code"`
	Keys       []string `json:"keys"`
	// Unmapped lists basis fragments that are not transcribable article keys, with the reason,
	// so the CPA sees them instead of the generator guessing.
	Unmapped   []string `json:"unmapped,omitempty"`
	BasisText  string   `json:"basis_text"`
	Confidence string   `json:"confidence"`
	Source     string   `json:"source"`
}

// Seed is an explicitly unreviewed transcription for LG-4.4 CPA sign-off.
type Seed struct {
	Status     string  `json:"status"`
	ReviewedBy *string `json:"reviewed_by"`
	Notice     string  `json:"notice"`
	Entries    []Entry `json:"entries"`
}

// ReadSeed decodes and validates the committed seed.
func ReadSeed() (Seed, error) {
	data, err := seedFile.ReadFile("rule_refs.json")
	if err != nil {
		return Seed{}, fmt.Errorf("read embedded rule refs: %w", err)
	}
	var seed Seed
	if err := json.Unmarshal(data, &seed); err != nil {
		return Seed{}, fmt.Errorf("decode rule refs seed: %w", err)
	}
	if err := ValidateSeed(seed); err != nil {
		return Seed{}, err
	}
	return seed, nil
}

// GenerateCatalog transcribes effective category rule bases from the migrated DB catalog.
func GenerateCatalog(ctx context.Context, db *sql.DB) (Seed, error) {
	rows, err := db.QueryContext(ctx, `SELECT regime_code, person_type, category_code, legal_basis
		FROM category_regime_rules ORDER BY regime_code, person_type, category_code`)
	if err != nil {
		return Seed{}, fmt.Errorf("query category rule catalog: %w", err)
	}
	defer rows.Close()
	seed := Seed{Status: "draft", Notice: "requires CPA sign-off at LG-4.4"}
	for rows.Next() {
		var entry Entry
		if err := rows.Scan(&entry.RegimeCode, &entry.PersonType, &entry.Category, &entry.BasisText); err != nil {
			return Seed{}, fmt.Errorf("scan category rule catalog: %w", err)
		}
		entry.Keys, entry.Unmapped = Transcribe(entry.BasisText)
		entry.Confidence, entry.Source = Confidence, SourceDescription
		seed.Entries = append(seed.Entries, entry)
	}
	if err := rows.Err(); err != nil {
		return Seed{}, fmt.Errorf("iterate category rule catalog: %w", err)
	}
	if err := ValidateSeed(seed); err != nil {
		return Seed{}, err
	}
	return seed, nil
}

// Encode writes stable, indented JSON and a trailing newline.
func Encode(w io.Writer, seed Seed) error {
	encoder := json.NewEncoder(w)
	encoder.SetIndent("", "  ")
	if err := encoder.Encode(seed); err != nil {
		return fmt.Errorf("encode rule refs seed: %w", err)
	}
	return nil
}

// ValidateSeed checks the review header, key shape, duplicate rules and document allow-list.
func ValidateSeed(seed Seed) error {
	if seed.Status != "draft" || seed.ReviewedBy != nil || seed.Notice != "requires CPA sign-off at LG-4.4" {
		return errors.New("rule refs seed must be a draft requiring CPA sign-off at LG-4.4")
	}
	seen := map[string]bool{}
	for _, entry := range seed.Entries {
		identity := entry.RegimeCode + "/" + entry.PersonType + "/" + entry.Category
		if entry.RegimeCode == "" || entry.PersonType == "" || entry.Category == "" || seen[identity] {
			return fmt.Errorf("invalid or duplicate rule refs entry %s", identity)
		}
		seen[identity] = true
		if entry.Confidence != Confidence || entry.Source != SourceDescription || strings.TrimSpace(entry.BasisText) == "" || len(entry.Keys)+len(entry.Unmapped) == 0 {
			return fmt.Errorf("invalid metadata for rule refs entry %s", identity)
		}
		for _, key := range entry.Keys {
			parts := strings.Split(key, ":")
			if !passagePattern.MatchString(key) || len(parts) < 2 || !allowedDocument(parts[0]) {
				return fmt.Errorf("invalid or non-allow-listed passage key %q", key)
			}
		}
	}
	return nil
}

func allowedDocument(code string) bool {
	return ingest.AllowedDocumentCode(code)
}

const (
	reasonNotArticle   = "not an article reference"
	reasonNotInCorpus  = "law not among the corpus sources"
	basisClauseDivider = ";"
)

// Transcribe splits a catalog basis into clauses and returns the allow-listed article keys
// plus every fragment it could not transcribe, each with its reason. It never guesses.
func Transcribe(basis string) (keys, unmapped []string) {
	for _, clause := range strings.Split(basis, basisClauseDivider) {
		clause = strings.TrimSpace(clause)
		if clause == "" {
			continue
		}
		parsed, err := ParseBasis(clause)
		if err != nil {
			unmapped = append(unmapped, clause+" ("+reasonNotArticle+")")
			continue
		}
		for _, key := range parsed {
			if allowedDocument(strings.SplitN(key, ":", 2)[0]) {
				keys = append(keys, key)
				continue
			}
			unmapped = append(unmapped, key+" ("+reasonNotInCorpus+")")
		}
	}
	if keys = compact(keys); keys == nil {
		keys = []string{}
	}
	return keys, unmapped
}

// ParseBasis mechanically extracts article keys; unrecognized legal text is an error.
func ParseBasis(basis string) ([]string, error) {
	var keys []string
	for _, clause := range strings.Split(basis, ";") {
		clause = strings.TrimSpace(clause)
		law, body, ok := splitLawAndArticle(clause)
		if !ok {
			return nil, fmt.Errorf("unparseable legal basis %q", basis)
		}
		body = strings.TrimSuffix(body, ".")
		body = strings.ReplaceAll(body, " y ", ", ")
		for _, item := range strings.Split(body, ",") {
			item = strings.TrimSpace(item)
			if item == "" {
				return nil, fmt.Errorf("unparseable legal basis %q", basis)
			}
			if match := rangePattern.FindStringSubmatch(item); match != nil {
				rangeKeys, err := expandRange(law, match[1], match[2])
				if err != nil {
					return nil, fmt.Errorf("%w in %q", err, basis)
				}
				keys = append(keys, rangeKeys...)
				continue
			}
			article := articlePattern.FindStringSubmatch(item)
			if article == nil {
				return nil, fmt.Errorf("unparseable article %q in %q", item, basis)
			}
			keys = append(keys, law+":"+article[1])
		}
	}
	if len(keys) == 0 {
		return nil, fmt.Errorf("unparseable legal basis %q", basis)
	}
	return compact(keys), nil
}

func expandRange(law, startText, endText string) ([]string, error) {
	startParts := strings.SplitN(startText, "-", 2)
	endParts := strings.SplitN(endText, "-", 2)
	start, err := strconv.Atoi(startParts[0])
	if err != nil {
		return nil, fmt.Errorf("invalid article range %q-%q", startText, endText)
	}
	end, err := strconv.Atoi(endParts[0])
	if err != nil || end < start || end-start > 100 {
		return nil, fmt.Errorf("invalid article range %q-%q", startText, endText)
	}
	if len(startParts) == 2 || len(endParts) == 2 {
		if start != end || len(startParts) != 2 || len(endParts) != 2 || len(startParts[1]) != 1 || len(endParts[1]) != 1 || endParts[1][0] < startParts[1][0] {
			return nil, fmt.Errorf("invalid article range %q-%q", startText, endText)
		}
		var keys []string
		for suffix := startParts[1][0]; suffix <= endParts[1][0]; suffix++ {
			keys = append(keys, fmt.Sprintf("%s:%d-%c", law, start, suffix))
		}
		return keys, nil
	}
	keys := make([]string, 0, end-start+1)
	for number := start; number <= end; number++ {
		keys = append(keys, fmt.Sprintf("%s:%d", law, number))
	}
	return keys, nil
}

func splitLawAndArticle(clause string) (string, string, bool) {
	fields := strings.Fields(clause)
	if len(fields) < 3 {
		return "", "", false
	}
	law := fields[0]
	markerIndex := 1
	if len(fields) >= 4 && strings.Trim(fields[1], "0123456789") == "" {
		markerIndex = 2 // Some basis strings qualify a law with its year: "LIF 2026 art. 24".
	}
	marker := strings.ToLower(fields[markerIndex])
	if marker != "art." && marker != "arts." && marker != "art" && marker != "arts" {
		return "", "", false
	}
	body := strings.TrimSpace(strings.TrimPrefix(clause, strings.Join(fields[:markerIndex+1], " ")+" "))
	return law, body, body != ""
}

func compact(values []string) []string {
	seen := make(map[string]struct{}, len(values))
	result := make([]string, 0, len(values))
	for _, value := range values {
		if _, ok := seen[value]; ok {
			continue
		}
		seen[value] = struct{}{}
		result = append(result, value)
	}
	return result
}

// Resolves accepts article references when the corpus has any child passage; deeper keys match exactly.
func Resolves(key string, passageKeys []string) bool {
	if !passagePattern.MatchString(key) {
		return false
	}
	articleLevel := strings.Count(key, ":") == 1
	for _, passageKey := range passageKeys {
		if passageKey == key || (articleLevel && strings.HasPrefix(passageKey, key+":")) {
			return true
		}
	}
	return false
}
