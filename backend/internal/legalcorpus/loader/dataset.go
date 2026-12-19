// Package loader contains pure validation for reviewable legal corpus datasets.
package loader

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"reflect"
	"regexp"
	"sort"
	"strings"
	"time"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/domain"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/ingest"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/refs"
	legalsources "github.com/romodevx/control-contable/backend/internal/legalcorpus/sources"
)

var (
	versionPattern = regexp.MustCompile(`^[0-9]{4}\.[0-9]+$`)
)

// Passage associates an ingest passage with its source document code.
type Passage struct {
	DocumentCode string
	ingest.Passage
}

// Dataset is the validated manifest, source snapshots and parsed JSONL rows.
type Dataset struct {
	Manifest ingest.Manifest
	Passages []Passage
	RuleRefs []refs.Entry
	Sources  map[string][]byte
}

// ValidateDataset checks metadata, official provenance, source hashes and passage integrity.
func ValidateDataset(d Dataset) error {
	if !versionPattern.MatchString(d.Manifest.Version) {
		return fmt.Errorf("invalid corpus version %q", d.Manifest.Version)
	}
	year, err := ParseFiscalYear(d.Manifest.Version)
	if err != nil {
		return err
	}
	if year < domain.MinFiscalYear || year > domain.MaxFiscalYear {
		return fmt.Errorf("invalid corpus fiscal year in version %q", d.Manifest.Version)
	}
	if len(d.Manifest.Documents) == 0 {
		return errors.New("corpus manifest has no documents")
	}
	if err := refs.ValidateSeed(refs.Seed{Status: "draft", Notice: "requires CPA sign-off at LG-4.4", Entries: d.RuleRefs}); err != nil {
		return fmt.Errorf("invalid catalog rule refs: %w", err)
	}
	docs := make(map[string]ingest.DocumentManifest, len(d.Manifest.Documents))
	derived := make([]Passage, 0, len(d.Passages))
	counts := map[string]int{}
	keys := map[string]bool{}
	for _, doc := range d.Manifest.Documents {
		if err := legalsources.ValidateDocumentCode(doc.Code); err != nil {
			return err
		}
		if _, ok := docs[doc.Code]; ok {
			return fmt.Errorf("duplicate document %s", doc.Code)
		}
		source := legalsources.Document{Code: doc.Code, Publisher: doc.Publisher, URL: doc.OfficialURL, SHA256: doc.SHA256, DOFDate: doc.DOFDate, EffectiveFrom: doc.EffectiveFrom}
		if err := legalsources.ValidateDocument(source); err != nil {
			return fmt.Errorf("document %s: %w", doc.Code, err)
		}
		sourceBytes, ok := d.Sources[doc.Code]
		if !ok {
			return fmt.Errorf("source snapshot missing for %s", doc.Code)
		}
		sourceHash := sha256.Sum256(sourceBytes)
		if hex.EncodeToString(sourceHash[:]) != doc.SHA256 {
			return fmt.Errorf("document source sha256 mismatch for %s", doc.Code)
		}
		text, err := (ingest.TextExtractor{}).Extract(sourceBytes, "")
		if err != nil {
			return fmt.Errorf("extract source snapshot for %s: %w", doc.Code, err)
		}
		sourcePassages, err := ingest.Split(doc.Code, text)
		if err != nil {
			return fmt.Errorf("split source snapshot for %s: %w", doc.Code, err)
		}
		for _, passage := range sourcePassages {
			derived = append(derived, Passage{DocumentCode: doc.Code, Passage: passage})
		}
		if _, err := time.Parse(time.RFC3339Nano, doc.RetrievedAt); err != nil {
			return fmt.Errorf("document %s has invalid retrieved_at: %w", doc.Code, err)
		}
		docs[doc.Code] = doc
	}
	for _, p := range d.Passages {
		if _, ok := docs[p.DocumentCode]; !ok {
			return fmt.Errorf("passage references unknown document %s", p.DocumentCode)
		}
		if err := legalsources.ValidatePassageKey(p.Key); err != nil {
			return fmt.Errorf("passage %s: %w", p.Key, err)
		}
		keyPrefix := p.DocumentCode + ":"
		invalidMetadata := strings.TrimSpace(p.Text) == "" || p.Ordinal < 1 || strings.TrimSpace(p.Key) == "" || strings.TrimSpace(p.Reference) == ""
		if invalidMetadata || !strings.HasPrefix(p.Key, keyPrefix) {
			return fmt.Errorf("invalid passage metadata for %s", p.DocumentCode)
		}
		if keys[p.Key] {
			return fmt.Errorf("duplicate passage key %s", p.Key)
		}
		keys[p.Key] = true
		h := sha256.Sum256([]byte(p.Text))
		if hex.EncodeToString(h[:]) != p.SHA256 {
			return fmt.Errorf("passage content sha256 mismatch for %s", p.Key)
		}
		if p.NormalizedText != domain.NormalizeText(p.Text) {
			return fmt.Errorf("passage normalized_text mismatch for %s", p.Key)
		}
		counts[p.DocumentCode]++
	}
	for code, doc := range docs {
		if counts[code] != doc.PassageCount {
			return fmt.Errorf("passage count mismatch for %s", code)
		}
	}
	if !samePassages(derived, d.Passages) {
		return errors.New("passages do not match source-derived passage content and order")
	}
	return nil
}

func samePassages(derived, supplied []Passage) bool {
	if len(derived) != len(supplied) {
		return false
	}
	for i := range derived {
		if !reflect.DeepEqual(derived[i], supplied[i]) {
			return false
		}
	}
	return true
}

// ValidateDocumentCode checks the safe uppercase identifier used in dataset filenames.
func ValidateDocumentCode(code string) error {
	return legalsources.ValidateDocumentCode(code)
}

// ParseFiscalYear extracts the four digit fiscal year from a validated version string.
func ParseFiscalYear(version string) (int, error) {
	if !versionPattern.MatchString(version) {
		return 0, fmt.Errorf("invalid corpus version %q", version)
	}
	var year int
	if _, err := fmt.Sscanf(version[:4], "%d", &year); err != nil {
		return 0, fmt.Errorf("parse fiscal year from corpus version %q: %w", version, err)
	}
	return year, nil
}

// Diff lists passage changes and curated rule-reference changes.
type Diff struct {
	Added, Removed, Changed []string
	RefsAdded, RefsRemoved  []string
}

// ComparePassages computes a stable diff using both content and citation metadata.
func ComparePassages(old, current []Passage) Diff {
	diff := Diff{}
	oldByKey := make(map[string]Passage, len(old))
	for _, p := range old {
		oldByKey[p.Key] = p
	}
	newKeys := make(map[string]struct{}, len(current))
	for _, p := range current {
		newKeys[p.Key] = struct{}{}
		previous, ok := oldByKey[p.Key]
		if !ok {
			diff.Added = append(diff.Added, p.Key)
			continue
		}
		if previous.SHA256 != p.SHA256 || previous.Reference != p.Reference || previous.Ordinal != p.Ordinal {
			diff.Changed = append(diff.Changed, p.Key)
		}
	}
	for _, p := range old {
		if _, ok := newKeys[p.Key]; !ok {
			diff.Removed = append(diff.Removed, p.Key)
		}
	}
	sort.Strings(diff.Added)
	sort.Strings(diff.Removed)
	sort.Strings(diff.Changed)
	return diff
}

// CompareRuleRefs computes stable added and removed rule-to-passage mappings.
func CompareRuleRefs(old, current []refs.Entry) (added, removed []string) {
	oldKeys, currentKeys := make(map[string]bool), make(map[string]bool)
	for _, entry := range old {
		for _, key := range entry.Keys {
			oldKeys[referenceID(entry, key)] = true
		}
	}
	for _, entry := range current {
		for _, key := range entry.Keys {
			currentKeys[referenceID(entry, key)] = true
		}
	}
	for key := range currentKeys {
		if !oldKeys[key] {
			added = append(added, key)
		}
	}
	for key := range oldKeys {
		if !currentKeys[key] {
			removed = append(removed, key)
		}
	}
	sort.Strings(added)
	sort.Strings(removed)
	return added, removed
}

func referenceID(entry refs.Entry, key string) string {
	return entry.RegimeCode + "/" + entry.PersonType + "/" + entry.Category + "/" + key
}
