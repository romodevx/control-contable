// Package postgres persists reviewed corpus datasets and performs owner-only lifecycle changes.
package postgres

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"strings"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/loader"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/refs"
	"github.com/romodevx/control-contable/backend/migrations"
)

// Load validates first, then inserts the entire draft atomically under cc_legal_loader.
func Load(ctx context.Context, db *sql.DB, data loader.Dataset) error {
	if err := loader.ValidateDataset(data); err != nil {
		return fmt.Errorf("validate corpus before load: %w", err)
	}
	if err := migrations.RequireOwner(ctx, db); err != nil {
		return fmt.Errorf("corpus load requires cc_owner connection: %w", err)
	}
	year, err := loader.ParseFiscalYear(data.Manifest.Version)
	if err != nil {
		return fmt.Errorf("parse corpus fiscal year: %w", err)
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
	err = tx.QueryRowContext(ctx, "SELECT id,status FROM corpus_versions WHERE fiscal_year=$1 AND version=$2 FOR UPDATE", year, data.Manifest.Version).Scan(&id, &status)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		return fmt.Errorf("find corpus version: %w", err)
	}
	if !errors.Is(err, sql.ErrNoRows) {
		if status != "draft" {
			return fmt.Errorf("corpus version %s is %s", data.Manifest.Version, status)
		}
		match, err := rowsMatch(ctx, tx, id, data)
		if err != nil {
			return fmt.Errorf("compare existing corpus rows: %w", err)
		}
		if match {
			return tx.Commit()
		}
		return fmt.Errorf("draft corpus version %s already contains different content", data.Manifest.Version)
	}
	if err := tx.QueryRowContext(ctx, "INSERT INTO corpus_versions (fiscal_year,version) VALUES ($1,$2) RETURNING id", year, data.Manifest.Version).Scan(&id); err != nil {
		return fmt.Errorf("create draft corpus version: %w", err)
	}
	for _, doc := range data.Manifest.Documents {
		var docID string
		query := "INSERT INTO corpus_documents (corpus_version_id,code,publisher,dof_date,effective_from,official_url,source_sha256,retrieved_at) VALUES ($1,$2,$3,$4,$5,$6,$7,$8) RETURNING id"
		if err := tx.QueryRowContext(ctx, query, id, doc.Code, doc.Publisher, doc.DOFDate, doc.EffectiveFrom, doc.OfficialURL, doc.SHA256, doc.RetrievedAt).Scan(&docID); err != nil {
			return fmt.Errorf("insert document %s: %w", doc.Code, err)
		}
		for _, passage := range data.Passages {
			if passage.DocumentCode != doc.Code {
				continue
			}
			query := "INSERT INTO corpus_passages (document_id,passage_key,reference,ordinal,text,normalized_text,content_sha256) VALUES ($1,$2,$3,$4,$5,$6,$7)"
			_, err := tx.ExecContext(ctx, query, docID, passage.Key, passage.Reference, passage.Ordinal, passage.Text, passage.NormalizedText, passage.SHA256)
			if err != nil {
				return fmt.Errorf("insert passage %s: %w", passage.Key, err)
			}
		}
	}
	if _, err := tx.ExecContext(ctx, "DELETE FROM rule_legal_refs"); err != nil {
		return fmt.Errorf("replace rule legal refs: %w", err)
	}
	for _, entry := range data.RuleRefs {
		for _, key := range entry.Keys {
			_, err := tx.ExecContext(ctx, `INSERT INTO rule_legal_refs (regime_code,person_type,category_code,passage_key)
				VALUES ($1,$2,$3,$4)`, entry.RegimeCode, entry.PersonType, entry.Category, key)
			if err != nil {
				return fmt.Errorf("insert rule legal ref %s/%s/%s %s: %w", entry.RegimeCode, entry.PersonType, entry.Category, key, err)
			}
		}
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("commit corpus load: %w", err)
	}
	return nil
}

func rowsMatch(ctx context.Context, tx *sql.Tx, id string, data loader.Dataset) (bool, error) {
	var docs, passages int
	if err := tx.QueryRowContext(ctx, "SELECT count(*) FROM corpus_documents WHERE corpus_version_id=$1", id).Scan(&docs); err != nil {
		return false, fmt.Errorf("count corpus documents: %w", err)
	}
	query := "SELECT count(*) FROM corpus_passages p JOIN corpus_documents d ON d.id=p.document_id WHERE d.corpus_version_id=$1"
	if err := tx.QueryRowContext(ctx, query, id).Scan(&passages); err != nil {
		return false, fmt.Errorf("count corpus passages: %w", err)
	}
	var refsCount int
	if err := tx.QueryRowContext(ctx, "SELECT count(*) FROM rule_legal_refs").Scan(&refsCount); err != nil {
		return false, fmt.Errorf("count rule legal refs: %w", err)
	}
	expectedRefs := 0
	for _, entry := range data.RuleRefs {
		expectedRefs += len(entry.Keys)
	}
	if docs != len(data.Manifest.Documents) || passages != len(data.Passages) || refsCount != expectedRefs {
		return false, nil
	}
	for _, entry := range data.RuleRefs {
		for _, key := range entry.Keys {
			var found bool
			if err := tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM rule_legal_refs
				WHERE regime_code=$1 AND person_type=$2 AND category_code=$3 AND passage_key=$4)`,
				entry.RegimeCode, entry.PersonType, entry.Category, key).Scan(&found); err != nil {
				return false, fmt.Errorf("read rule legal ref %s: %w", key, err)
			}
			if !found {
				return false, nil
			}
		}
	}
	for _, expected := range data.Manifest.Documents {
		var code, publisher, dof, effective, url, hash string
		query := "SELECT code,publisher,dof_date::text,effective_from::text,official_url,source_sha256 FROM corpus_documents WHERE corpus_version_id=$1 AND code=$2"
		if err := tx.QueryRowContext(ctx, query, id, expected.Code).Scan(&code, &publisher, &dof, &effective, &url, &hash); err != nil {
			return false, fmt.Errorf("read corpus document %s: %w", expected.Code, err)
		}
		if publisher != expected.Publisher || dof != expected.DOFDate || effective != expected.EffectiveFrom || url != expected.OfficialURL || hash != expected.SHA256 {
			return false, nil
		}
	}
	for _, expected := range data.Passages {
		var reference, text, normalized, hash string
		var ordinal int
		query := "SELECT p.reference,p.ordinal,p.text,p.normalized_text,p.content_sha256 FROM corpus_passages p JOIN corpus_documents d ON d.id=p.document_id WHERE d.corpus_version_id=$1 AND d.code=$2 AND p.passage_key=$3"
		if err := tx.QueryRowContext(ctx, query, id, expected.DocumentCode, expected.Key).Scan(&reference, &ordinal, &text, &normalized, &hash); err != nil {
			return false, fmt.Errorf("read corpus passage %s: %w", expected.Key, err)
		}
		if reference != expected.Reference || ordinal != expected.Ordinal || text != expected.Text || normalized != expected.NormalizedText || hash != expected.SHA256 {
			return false, nil
		}
	}
	return true, nil
}

// Lifecycle executes an owner-only approval, activation, or retirement step.
func Lifecycle(ctx context.Context, db *sql.DB, action, version, cpaReference string, allowLowConfidence ...bool) error {
	if err := migrations.RequireOwner(ctx, db); err != nil {
		return fmt.Errorf("corpus lifecycle requires cc_owner connection: %w", err)
	}
	year, err := loader.ParseFiscalYear(version)
	if err != nil {
		return err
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
		seed, seedErr := refs.ReadSeed()
		if seedErr != nil {
			return seedErr
		}
		lowConfidence := false
		for _, entry := range seed.Entries {
			if entry.Confidence == refs.Confidence {
				lowConfidence = true
				break
			}
		}
		if lowConfidence && (len(allowLowConfidence) == 0 || !allowLowConfidence[0]) {
			return errors.New("cannot approve while rule refs contain low-confidence entries; pass -allow-low-confidence after CPA review")
		}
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
			if _, err := tx.ExecContext(ctx, "UPDATE corpus_versions SET status='retired' WHERE id=$1", activeID); err != nil {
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
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("commit corpus lifecycle: %w", err)
	}
	return nil
}

// CompareActive computes stable passage-key changes against the active version.
func CompareActive(ctx context.Context, db *sql.DB, data loader.Dataset) (loader.Diff, error) {
	if err := loader.ValidateDataset(data); err != nil {
		return loader.Diff{}, fmt.Errorf("validate corpus for comparison: %w", err)
	}
	oldRefs, err := readRuleRefs(ctx, db)
	if err != nil {
		return loader.Diff{}, err
	}
	year, err := loader.ParseFiscalYear(data.Manifest.Version)
	if err != nil {
		return loader.Diff{}, fmt.Errorf("parse corpus fiscal year: %w", err)
	}
	var activeID string
	query := "SELECT id FROM corpus_versions WHERE fiscal_year=$1 AND status='active'"
	if err := db.QueryRowContext(ctx, query, year).Scan(&activeID); errors.Is(err, sql.ErrNoRows) {
		diff := loader.ComparePassages(nil, data.Passages)
		diff.RefsAdded, diff.RefsRemoved = loader.CompareRuleRefs(oldRefs, data.RuleRefs)
		return diff, nil
	} else if err != nil {
		return loader.Diff{}, fmt.Errorf("find active corpus version: %w", err)
	}
	query = "SELECT p.passage_key,p.reference,p.ordinal,p.content_sha256 FROM corpus_passages p JOIN corpus_documents d ON d.id=p.document_id WHERE d.corpus_version_id=$1"
	rows, err := db.QueryContext(ctx, query, activeID)
	if err != nil {
		return loader.Diff{}, fmt.Errorf("read active corpus passages: %w", err)
	}
	defer rows.Close()
	old := []loader.Passage{}
	for rows.Next() {
		var passage loader.Passage
		if err := rows.Scan(&passage.Key, &passage.Reference, &passage.Ordinal, &passage.SHA256); err != nil {
			return loader.Diff{}, fmt.Errorf("scan active corpus passage: %w", err)
		}
		old = append(old, passage)
	}
	if err := rows.Err(); err != nil {
		return loader.Diff{}, fmt.Errorf("iterate active corpus passages: %w", err)
	}
	diff := loader.ComparePassages(old, data.Passages)
	diff.RefsAdded, diff.RefsRemoved = loader.CompareRuleRefs(oldRefs, data.RuleRefs)
	return diff, nil
}

func readRuleRefs(ctx context.Context, db *sql.DB) ([]refs.Entry, error) {
	rows, err := db.QueryContext(ctx, `SELECT regime_code,person_type,category_code,passage_key
		FROM rule_legal_refs ORDER BY regime_code,person_type,category_code,passage_key`)
	if err != nil {
		return nil, fmt.Errorf("read rule legal refs: %w", err)
	}
	defer rows.Close()
	entries := map[string]*refs.Entry{}
	var ordered []string
	for rows.Next() {
		var entry refs.Entry
		var key string
		if err := rows.Scan(&entry.RegimeCode, &entry.PersonType, &entry.Category, &key); err != nil {
			return nil, fmt.Errorf("scan rule legal ref: %w", err)
		}
		id := entry.RegimeCode + "/" + entry.PersonType + "/" + entry.Category
		if entries[id] == nil {
			entry.Confidence, entry.Source, entry.BasisText = refs.Confidence, refs.SourceDescription, "stored catalog legal basis"
			entries[id] = &entry
			ordered = append(ordered, id)
		}
		entries[id].Keys = append(entries[id].Keys, key)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate rule legal refs: %w", err)
	}
	result := make([]refs.Entry, 0, len(ordered))
	for _, id := range ordered {
		result = append(result, *entries[id])
	}
	return result, nil
}

// VerifyRefs returns rule references that do not resolve within the requested corpus version.
func VerifyRefs(ctx context.Context, db *sql.DB, version string) ([]string, error) {
	year, err := loader.ParseFiscalYear(version)
	if err != nil {
		return nil, err
	}
	var versionID string
	if err := db.QueryRowContext(ctx, "SELECT id FROM corpus_versions WHERE fiscal_year=$1 AND version=$2", year, version).Scan(&versionID); err != nil {
		return nil, fmt.Errorf("find corpus version %s: %w", version, err)
	}
	rows, err := db.QueryContext(ctx, `SELECT p.passage_key FROM corpus_passages p
		JOIN corpus_documents d ON d.id=p.document_id WHERE d.corpus_version_id=$1`, versionID)
	if err != nil {
		return nil, fmt.Errorf("read passage keys for %s: %w", version, err)
	}
	var passageKeys []string
	for rows.Next() {
		var key string
		if err := rows.Scan(&key); err != nil {
			_ = rows.Close()
			return nil, fmt.Errorf("scan passage key: %w", err)
		}
		passageKeys = append(passageKeys, key)
	}
	if err := rows.Err(); err != nil {
		_ = rows.Close()
		return nil, fmt.Errorf("iterate passage keys: %w", err)
	}
	if err := rows.Close(); err != nil {
		return nil, fmt.Errorf("close passage keys: %w", err)
	}
	entries, err := readRuleRefs(ctx, db)
	if err != nil {
		return nil, err
	}
	var unresolved []string
	for _, entry := range entries {
		for _, key := range entry.Keys {
			if !refs.Resolves(key, passageKeys) {
				unresolved = append(unresolved, entry.RegimeCode+"/"+entry.PersonType+"/"+entry.Category+" "+key)
			}
		}
	}
	return unresolved, nil
}
