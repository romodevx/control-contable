// Package loader validates reviewable corpus output and persists draft versions.
package loader

import (
	"bufio"
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"time"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/domain"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/ingest"
	"github.com/romodevx/control-contable/backend/migrations"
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
	Sources  map[string][]byte
}

// ReadDataset reads manifest.json, each source snapshot and each document's JSONL.
func ReadDataset(dir string) (Dataset, error) {
	var d Dataset
	b, err := os.ReadFile(filepath.Join(dir, "manifest.json")) //nolint:gosec // fixed filename inside the operator-selected corpus directory
	if err != nil {
		return d, fmt.Errorf("read corpus manifest: %w", err)
	}
	if err := json.Unmarshal(b, &d.Manifest); err != nil {
		return d, fmt.Errorf("decode corpus manifest: %w", err)
	}
	d.Sources = make(map[string][]byte, len(d.Manifest.Documents))
	for _, doc := range d.Manifest.Documents {
		if !documentCodePattern.MatchString(doc.Code) {
			return Dataset{}, fmt.Errorf("invalid document code %q", doc.Code)
		}
		source, err := os.ReadFile(filepath.Join(dir, doc.Code+".source")) //nolint:gosec // doc.Code was restricted to safe filename characters
		if err != nil {
			return Dataset{}, fmt.Errorf("read source snapshot for %s: %w", doc.Code, err)
		}
		d.Sources[doc.Code] = source
		f, err := os.Open(filepath.Join(dir, doc.Code+".jsonl")) //nolint:gosec // doc.Code was restricted to safe filename characters
		if err != nil {
			return Dataset{}, fmt.Errorf("open passages for %s: %w", doc.Code, err)
		}
		s := bufio.NewScanner(f)
		s.Buffer(make([]byte, 64*1024), 8*1024*1024)
		for line := 1; s.Scan(); line++ {
			var p ingest.Passage
			if err := json.Unmarshal(s.Bytes(), &p); err != nil {
				_ = f.Close()
				return Dataset{}, fmt.Errorf("decode %s.jsonl:%d: %w", doc.Code, line, err)
			}
			d.Passages = append(d.Passages, Passage{DocumentCode: doc.Code, Passage: p})
		}
		scanErr, closeErr := s.Err(), f.Close()
		if scanErr != nil {
			return Dataset{}, fmt.Errorf("read passages for %s: %w", doc.Code, scanErr)
		}
		if closeErr != nil {
			return Dataset{}, closeErr
		}
	}
	return d, ValidateDataset(d)
}

var (
	versionPattern      = regexp.MustCompile(`^[0-9]{4}\.[0-9]+$`)
	documentCodePattern = regexp.MustCompile(`^[A-Z][A-Z0-9_]{0,31}$`)
)

// ValidateDataset checks metadata, official provenance, source hashes and passage integrity.
func ValidateDataset(d Dataset) error {
	if !versionPattern.MatchString(d.Manifest.Version) {
		return fmt.Errorf("invalid corpus version %q", d.Manifest.Version)
	}
	var year int
	if _, err := fmt.Sscanf(d.Manifest.Version[:4], "%d", &year); err != nil || year < 2000 || year > 2200 {
		return fmt.Errorf("invalid corpus fiscal year in version %q", d.Manifest.Version)
	}
	if len(d.Manifest.Documents) == 0 {
		return errors.New("corpus manifest has no documents")
	}
	docs := make(map[string]ingest.DocumentManifest, len(d.Manifest.Documents))
	counts := map[string]int{}
	keys := map[string]bool{}
	for _, doc := range d.Manifest.Documents {
		if _, ok := docs[doc.Code]; ok {
			return fmt.Errorf("duplicate document %s", doc.Code)
		}
		source := ingest.Source{Code: doc.Code, Publisher: doc.Publisher, URL: doc.OfficialURL, SHA256: doc.SHA256, DOFDate: doc.DOFDate, EffectiveFrom: doc.EffectiveFrom}
		if err := ingest.ValidateSource(source); err != nil {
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
		if _, err := time.Parse(time.RFC3339Nano, doc.RetrievedAt); err != nil {
			return fmt.Errorf("document %s has invalid retrieved_at", doc.Code)
		}
		docs[doc.Code] = doc
	}
	for _, p := range d.Passages {
		if _, ok := docs[p.DocumentCode]; !ok {
			return fmt.Errorf("passage references unknown document %s", p.DocumentCode)
		}
		if strings.TrimSpace(p.Text) == "" || p.Ordinal < 1 || strings.TrimSpace(p.Key) == "" || strings.TrimSpace(p.Reference) == "" {
			return fmt.Errorf("invalid passage metadata for %s", p.DocumentCode)
		}
		key := p.DocumentCode + ":" + p.Key
		if keys[key] {
			return fmt.Errorf("duplicate passage key %s", p.Key)
		}
		keys[key] = true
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
	return nil
}

// Load validates first, then inserts the entire draft atomically under cc_legal_loader.
func Load(ctx context.Context, db *sql.DB, d Dataset) error {
	if err := ValidateDataset(d); err != nil {
		return err
	}
	if err := migrations.RequireOwner(ctx, db); err != nil {
		return fmt.Errorf("corpus load requires cc_owner connection: %w", err)
	}
	var year int
	if _, err := fmt.Sscanf(d.Manifest.Version[:4], "%d", &year); err != nil {
		return fmt.Errorf("invalid fiscal year: %w", err)
	}
	tx, err := db.BeginTx(ctx, nil)
	if err != nil {
		return fmt.Errorf("begin corpus load: %w", err)
	}
	defer func() { _ = tx.Rollback() }()
	if _, err := tx.ExecContext(ctx, "SET LOCAL ROLE cc_legal_loader"); err != nil {
		return fmt.Errorf("set corpus loader role: %w", err)
	}
	var id, status string
	err = tx.QueryRowContext(ctx, "SELECT id,status FROM corpus_versions WHERE fiscal_year=$1 AND version=$2 FOR UPDATE", year, d.Manifest.Version).Scan(&id, &status)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		return fmt.Errorf("find corpus version: %w", err)
	}
	if !errors.Is(err, sql.ErrNoRows) {
		if status != "draft" {
			return fmt.Errorf("corpus version %s is %s", d.Manifest.Version, status)
		}
		match, err := rowsMatch(ctx, tx, id, d)
		if err != nil {
			return err
		}
		if match {
			return tx.Commit()
		}
		return fmt.Errorf("draft corpus version %s already contains different content", d.Manifest.Version)
	}
	if err := tx.QueryRowContext(ctx, "INSERT INTO corpus_versions (fiscal_year,version) VALUES ($1,$2) RETURNING id", year, d.Manifest.Version).Scan(&id); err != nil {
		return fmt.Errorf("create draft corpus version: %w", err)
	}
	for _, doc := range d.Manifest.Documents {
		var docID string
		q := "INSERT INTO corpus_documents (corpus_version_id,code,publisher,dof_date,effective_from,official_url,source_sha256,retrieved_at) VALUES ($1,$2,$3,$4,$5,$6,$7,$8) RETURNING id"
		if err := tx.QueryRowContext(ctx, q, id, doc.Code, doc.Publisher, doc.DOFDate, doc.EffectiveFrom, doc.OfficialURL, doc.SHA256, doc.RetrievedAt).Scan(&docID); err != nil {
			return fmt.Errorf("insert document %s: %w", doc.Code, err)
		}
		for _, p := range d.Passages {
			if p.DocumentCode != doc.Code {
				continue
			}
			_, err := tx.ExecContext(ctx, "INSERT INTO corpus_passages (document_id,passage_key,reference,ordinal,text,normalized_text,content_sha256) VALUES ($1,$2,$3,$4,$5,$6,$7)", docID, p.Key, p.Reference, p.Ordinal, p.Text, p.NormalizedText, p.SHA256)
			if err != nil {
				return fmt.Errorf("insert passage %s: %w", p.Key, err)
			}
		}
	}
	return tx.Commit()
}

func rowsMatch(ctx context.Context, tx *sql.Tx, id string, d Dataset) (bool, error) {
	var docs, passages int
	if err := tx.QueryRowContext(ctx, "SELECT count(*) FROM corpus_documents WHERE corpus_version_id=$1", id).Scan(&docs); err != nil {
		return false, err
	}
	if err := tx.QueryRowContext(ctx, "SELECT count(*) FROM corpus_passages p JOIN corpus_documents d ON d.id=p.document_id WHERE d.corpus_version_id=$1", id).Scan(&passages); err != nil {
		return false, err
	}
	if docs != len(d.Manifest.Documents) || passages != len(d.Passages) {
		return false, nil
	}
	for _, expected := range d.Manifest.Documents {
		var code, publisher, dof, effective, url, hash string
		if err := tx.QueryRowContext(ctx, "SELECT code,publisher,dof_date::text,effective_from::text,official_url,source_sha256 FROM corpus_documents WHERE corpus_version_id=$1 AND code=$2", id, expected.Code).Scan(&code, &publisher, &dof, &effective, &url, &hash); err != nil {
			return false, err
		}
		if publisher != expected.Publisher || dof != expected.DOFDate || effective != expected.EffectiveFrom || url != expected.OfficialURL || hash != expected.SHA256 {
			return false, nil
		}
	}
	for _, expected := range d.Passages {
		var reference, text, normalized, hash string
		var ordinal int
		err := tx.QueryRowContext(ctx, "SELECT p.reference,p.ordinal,p.text,p.normalized_text,p.content_sha256 FROM corpus_passages p JOIN corpus_documents d ON d.id=p.document_id WHERE d.corpus_version_id=$1 AND d.code=$2 AND p.passage_key=$3", id, expected.DocumentCode, expected.Key).Scan(&reference, &ordinal, &text, &normalized, &hash)
		if err != nil {
			return false, err
		}
		if reference != expected.Reference || ordinal != expected.Ordinal || text != expected.Text || normalized != expected.NormalizedText || hash != expected.SHA256 {
			return false, nil
		}
	}
	return true, nil
}

// Lifecycle executes an owner-only approval, activation, or retirement step.
// Lifecycle executes an owner-only approval, activation, or retirement step.
func Lifecycle(ctx context.Context, db *sql.DB, action, version, cpaReference string) error {
	if err := migrations.RequireOwner(ctx, db); err != nil {
		return err
	}
	var year int
	if !versionPattern.MatchString(version) {
		return fmt.Errorf("invalid corpus version %q", version)
	}
	if _, err := fmt.Sscanf(version[:4], "%d", &year); err != nil {
		return fmt.Errorf("invalid corpus version %q", version)
	}
	tx, err := db.BeginTx(ctx, nil)
	if err != nil {
		return fmt.Errorf("begin lifecycle transaction: %w", err)
	}
	defer func() { _ = tx.Rollback() }()
	var id, status string
	if err := tx.QueryRowContext(ctx, "SELECT id,status FROM corpus_versions WHERE fiscal_year=$1 AND version=$2 FOR UPDATE", year, version).Scan(&id, &status); err != nil {
		return fmt.Errorf("find corpus version: %w", err)
	}
	switch action {
	case "approve":
		if strings.TrimSpace(cpaReference) == "" {
			return errors.New("CPA reference is required")
		}
		if status != "draft" {
			return fmt.Errorf("cannot approve corpus version in %s status", status)
		}
		_, err = tx.ExecContext(ctx, "UPDATE corpus_versions SET status='approved',approved_at=now(),approved_by=$2 WHERE id=$1", id, cpaReference)
	case "activate":
		if status != "approved" {
			return fmt.Errorf("cannot activate corpus version in %s status", status)
		}
		var activeID string
		err = tx.QueryRowContext(ctx, "SELECT id FROM corpus_versions WHERE fiscal_year=$1 AND status='active' FOR UPDATE", year).Scan(&activeID)
		if err != nil && !errors.Is(err, sql.ErrNoRows) {
			return fmt.Errorf("find active corpus version: %w", err)
		}
		if err == nil && activeID != id {
			if _, err = tx.ExecContext(ctx, "UPDATE corpus_versions SET status='retired' WHERE id=$1", activeID); err != nil {
				return fmt.Errorf("retire previous corpus version: %w", err)
			}
		}
		_, err = tx.ExecContext(ctx, "UPDATE corpus_versions SET status='active' WHERE id=$1", id)
	case "retire":
		if status != "active" {
			return fmt.Errorf("cannot retire corpus version in %s status", status)
		}
		_, err = tx.ExecContext(ctx, "UPDATE corpus_versions SET status='retired' WHERE id=$1", id)
	default:
		return fmt.Errorf("unknown lifecycle action %q", action)
	}
	if err != nil {
		return fmt.Errorf("%s corpus version: %w", action, err)
	}
	return tx.Commit()
}

// Diff lists added, removed and hash-changed passage keys.
type Diff struct{ Added, Removed, Changed []string }

// CompareActive computes stable passage-key changes against the active version.
// CompareActive computes stable passage-key changes against the active version.
func CompareActive(ctx context.Context, db *sql.DB, data Dataset) (Diff, error) {
	var diff Diff
	if err := ValidateDataset(data); err != nil {
		return diff, err
	}
	var activeID string
	year := 0
	_, err := fmt.Sscanf(data.Manifest.Version[:4], "%d", &year)
	if err != nil {
		return diff, err
	}
	err = db.QueryRowContext(ctx, "SELECT id FROM corpus_versions WHERE fiscal_year=$1 AND status='active'", year).Scan(&activeID)
	if errors.Is(err, sql.ErrNoRows) {
		for _, p := range data.Passages {
			diff.Added = append(diff.Added, p.Key)
		}
		return diff, nil
	}
	if err != nil {
		return diff, err
	}
	old := map[string]string{}
	rows, err := db.QueryContext(ctx, "SELECT p.passage_key,p.content_sha256 FROM corpus_passages p JOIN corpus_documents d ON d.id=p.document_id WHERE d.corpus_version_id=$1", activeID)
	if err != nil {
		return diff, err
	}
	for rows.Next() {
		var key, hash string
		if err := rows.Scan(&key, &hash); err != nil {
			rows.Close()
			return diff, err
		}
		old[key] = hash
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		return diff, err
	}
	rows.Close()
	newKeys := map[string]string{}
	for _, p := range data.Passages {
		newKeys[p.Key] = p.SHA256
		if hash, ok := old[p.Key]; !ok {
			diff.Added = append(diff.Added, p.Key)
		} else if hash != p.SHA256 {
			diff.Changed = append(diff.Changed, p.Key)
		}
	}
	for key := range old {
		if _, ok := newKeys[key]; !ok {
			diff.Removed = append(diff.Removed, key)
		}
	}
	sort.Strings(diff.Added)
	sort.Strings(diff.Removed)
	sort.Strings(diff.Changed)
	return diff, nil
}

// FallbackStatus records why advice must remain rules-only for a fiscal year.
type FallbackStatus struct {
	FiscalYear int
	Reason     string
}

// CheckStartup reports why legal grounding cannot be used for the current fiscal year.
func CheckStartup(ctx context.Context, db *sql.DB, fiscalYear int, enabled bool) FallbackStatus {
	if !enabled {
		return FallbackStatus{FiscalYear: fiscalYear}
	}
	var exists bool
	if err := db.QueryRowContext(ctx, "SELECT EXISTS (SELECT 1 FROM corpus_versions WHERE fiscal_year=$1 AND status='active')", fiscalYear).Scan(&exists); err != nil {
		return FallbackStatus{FiscalYear: fiscalYear, Reason: "corpus_unavailable"}
	}
	if !exists {
		return FallbackStatus{FiscalYear: fiscalYear, Reason: "corpus_missing"}
	}
	return FallbackStatus{FiscalYear: fiscalYear}
}
