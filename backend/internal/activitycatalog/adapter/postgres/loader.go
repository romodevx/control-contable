// Package postgres persists and searches versioned activity catalogs.
package postgres

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"sort"
	"strings"

	"github.com/romodevx/control-contable/backend/internal/activitycatalog/domain"
	"github.com/romodevx/control-contable/backend/internal/activitycatalog/loader"
	"github.com/romodevx/control-contable/backend/migrations"
)

// ErrChangedVersion means a version is already present with other content.
var ErrChangedVersion = errors.New("catalog version already exists with different content")

// ErrDigestMismatch means the CPA supplied a digest different from the stored one.
var ErrDigestMismatch = errors.New("expected content digest does not match stored catalog content digest")

// Load inserts a catalog in one transaction as cc_legal_loader; reloading identical content is a no-op.
func Load(ctx context.Context, db *sql.DB, d loader.Dataset) error {
	if err := loader.ValidateDataset(d); err != nil {
		return err
	}
	digest, err := loader.ContentDigest(d)
	if err != nil {
		return err
	}
	tx, err := db.BeginTx(ctx, nil)
	if err != nil {
		return fmt.Errorf("begin catalog load: %w", err)
	}
	defer func() { _ = tx.Rollback() }()
	if _, err := tx.ExecContext(ctx, "SET LOCAL ROLE cc_legal_loader"); err != nil {
		return fmt.Errorf("set loader role: %w", err)
	}
	var id, status string
	var stored sql.NullString
	err = tx.QueryRowContext(ctx, `SELECT id::text,status,content_digest FROM economic_activity_catalogs WHERE version=$1 FOR UPDATE`, d.Manifest.Version).Scan(&id, &status, &stored)
	if err == nil {
		if status != "draft" || !stored.Valid || stored.String != digest {
			return ErrChangedVersion
		}
		actual, e := digestStoredCatalog(ctx, tx, id)
		if e != nil {
			return e
		}
		if actual != digest {
			return ErrChangedVersion
		}
		return tx.Commit()
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return fmt.Errorf("find activity catalog: %w", err)
	}
	err = tx.QueryRowContext(ctx, `INSERT INTO economic_activity_catalogs(version,source_description,official_url,source_sha256,retrieved_at)
VALUES($1,$2,$3,$4,$5) RETURNING id::text`, d.Manifest.Version, d.Manifest.SourceDescription, d.Manifest.OfficialURL, d.Manifest.SourceSHA256, d.Manifest.RetrievedAt).Scan(&id)
	if err != nil {
		return fmt.Errorf("insert activity catalog: %w", err)
	}
	for _, a := range d.Activities {
		if _, err := tx.ExecContext(ctx, `INSERT INTO economic_activities(catalog_version,code,group_name,subgroup_name,description,includes) VALUES($1,$2,$3,$4,$5,$6)`, id, a.Code, a.GroupName, a.SubgroupName, a.Description, a.Includes); err != nil {
			return fmt.Errorf("insert activity %s: %w", a.Code, err)
		}
	}
	for _, h := range d.Hints {
		if _, err := tx.ExecContext(ctx, `INSERT INTO activity_category_hints(catalog_version,group_name,category_code,confidence,reviewed) VALUES($1,$2,$3,$4,$5)`, id, h.GroupName, h.CategoryCode, h.Confidence, h.Reviewed); err != nil {
			return fmt.Errorf("insert activity hint %s/%s: %w", h.GroupName, h.CategoryCode, err)
		}
	}
	if _, err := tx.ExecContext(ctx, `UPDATE economic_activity_catalogs SET content_digest=$2 WHERE id=$1`, id, digest); err != nil {
		return fmt.Errorf("store activity content digest: %w", err)
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("commit activity catalog load: %w", err)
	}
	return nil
}

func digestStoredCatalog(ctx context.Context, tx *sql.Tx, id string) (string, error) {
	var d loader.Dataset
	var retrieved string
	if err := tx.QueryRowContext(ctx, `SELECT version,source_description,official_url,source_sha256,to_char(retrieved_at,'YYYY-MM-DD') FROM economic_activity_catalogs WHERE id=$1`, id).
		Scan(&d.Manifest.Version, &d.Manifest.SourceDescription, &d.Manifest.OfficialURL, &d.Manifest.SourceSHA256, &retrieved); err != nil {
		return "", fmt.Errorf("read catalog manifest: %w", err)
	}
	d.Manifest.RetrievedAt = retrieved
	rows, err := tx.QueryContext(ctx, `SELECT code,group_name,subgroup_name,description,includes FROM economic_activities WHERE catalog_version=$1 ORDER BY code`, id)
	if err != nil {
		return "", err
	}
	for rows.Next() {
		var a loader.Activity
		if err := rows.Scan(&a.Code, &a.GroupName, &a.SubgroupName, &a.Description, &a.Includes); err != nil {
			_ = rows.Close()
			return "", err
		}
		d.Activities = append(d.Activities, a)
	}
	if err := rows.Close(); err != nil {
		return "", err
	}
	if err := rows.Err(); err != nil {
		return "", err
	}
	rows, err = tx.QueryContext(ctx, `SELECT group_name,category_code,confidence,reviewed FROM activity_category_hints WHERE catalog_version=$1 ORDER BY group_name,category_code`, id)
	if err != nil {
		return "", err
	}
	for rows.Next() {
		var h loader.Hint
		if err := rows.Scan(&h.GroupName, &h.CategoryCode, &h.Confidence, &h.Reviewed); err != nil {
			_ = rows.Close()
			return "", err
		}
		d.Hints = append(d.Hints, h)
	}
	if err := rows.Close(); err != nil {
		return "", err
	}
	if err := rows.Err(); err != nil {
		return "", err
	}
	return loader.ContentDigest(d)
}

// Lifecycle performs owner-only approval, activation, retirement or verification.
func Lifecycle(ctx context.Context, db *sql.DB, action, version, cpa, expectedDigest string) error {
	if err := migrations.RequireOwner(ctx, db); err != nil {
		return fmt.Errorf("catalog lifecycle requires cc_owner: %w", err)
	}
	tx, err := db.BeginTx(ctx, nil)
	if err != nil {
		return fmt.Errorf("begin catalog lifecycle: %w", err)
	}
	defer func() { _ = tx.Rollback() }()
	var id, status string
	var stored sql.NullString
	if err := tx.QueryRowContext(ctx, `SELECT id::text,status,content_digest FROM economic_activity_catalogs WHERE version=$1 FOR UPDATE`, version).Scan(&id, &status, &stored); err != nil {
		return fmt.Errorf("find activity catalog: %w", err)
	}
	switch action {
	case "approve":
		if err := loader.ValidateCPAReference(cpa); err != nil {
			return err
		}
		if len(expectedDigest) != 64 || strings.Trim(expectedDigest, "0123456789abcdef") != "" {
			return errors.New("content digest must be 64 lowercase hexadecimal characters")
		}
		if !stored.Valid || stored.String != expectedDigest {
			return ErrDigestMismatch
		}
		actual, e := digestStoredCatalog(ctx, tx, id)
		if e != nil {
			return e
		}
		if actual != stored.String {
			return ErrChangedVersion
		}
		var unreviewed int
		if err := tx.QueryRowContext(ctx, `SELECT count(*) FROM activity_category_hints WHERE catalog_version=$1 AND NOT reviewed`, id).Scan(&unreviewed); err != nil {
			return err
		}
		if unreviewed > 0 {
			return errors.New("all activity category hints require CPA review before approval")
		}
		if _, err := tx.ExecContext(ctx, `UPDATE economic_activity_catalogs SET status='approved',approved_at=now(),approved_by=$2,approval_note='CPA reviewed activity catalog' WHERE id=$1`, id, cpa); err != nil {
			return fmt.Errorf("approve activity catalog: %w", err)
		}
	case "activate":
		if status != "approved" {
			return errors.New("only an approved activity catalog can be activated")
		}
		if _, err := tx.ExecContext(ctx, `UPDATE economic_activity_catalogs SET status='retired' WHERE status='active'`); err != nil {
			return err
		}
		if _, err := tx.ExecContext(ctx, `UPDATE economic_activity_catalogs SET status='active' WHERE id=$1`, id); err != nil {
			return fmt.Errorf("activate activity catalog: %w", err)
		}
	case "retire":
		if status != "active" {
			return errors.New("only an active activity catalog can be retired")
		}
		if _, err := tx.ExecContext(ctx, `UPDATE economic_activity_catalogs SET status='retired' WHERE id=$1`, id); err != nil {
			return err
		}
	case "verify":
		if !stored.Valid {
			return errors.New("catalog has no content digest")
		}
		actual, e := digestStoredCatalog(ctx, tx, id)
		if e != nil {
			return e
		}
		if actual != stored.String {
			return ErrChangedVersion
		}
	default:
		return fmt.Errorf("unknown lifecycle action %q", action)
	}
	if err := tx.Commit(); err != nil {
		return fmt.Errorf("commit catalog lifecycle: %w", err)
	}
	return nil
}

var _ domain.ActivitySearch = Repository{}

// Diff compares the proposed dataset with the currently active catalog.
func Diff(ctx context.Context, db *sql.DB, d loader.Dataset) (loader.Diff, error) {
	tx, err := db.BeginTx(ctx, nil)
	if err != nil {
		return loader.Diff{}, fmt.Errorf("begin catalog diff: %w", err)
	}
	defer func() { _ = tx.Rollback() }()
	var activeID sql.NullString
	if err := tx.QueryRowContext(ctx, `SELECT id::text FROM economic_activity_catalogs WHERE status='active'`).Scan(&activeID); err != nil && !errors.Is(err, sql.ErrNoRows) {
		return loader.Diff{}, fmt.Errorf("find active catalog: %w", err)
	}
	diff := loader.Diff{}
	old := map[string]loader.Activity{}
	oldHints := map[string]loader.Hint{}
	if activeID.Valid {
		rows, e := tx.QueryContext(ctx, `SELECT code,group_name,subgroup_name,description,includes FROM economic_activities WHERE catalog_version=$1 ORDER BY code`, activeID.String)
		if e != nil {
			return loader.Diff{}, e
		}
		for rows.Next() {
			var a loader.Activity
			if e := rows.Scan(&a.Code, &a.GroupName, &a.SubgroupName, &a.Description, &a.Includes); e != nil {
				_ = rows.Close()
				return loader.Diff{}, e
			}
			old[a.Code] = a
		}
		if e := rows.Close(); e != nil {
			return loader.Diff{}, e
		}
		if e := rows.Err(); e != nil {
			return loader.Diff{}, e
		}
		hintRows, e := tx.QueryContext(ctx, `SELECT group_name,category_code,confidence,reviewed FROM activity_category_hints WHERE catalog_version=$1 ORDER BY group_name,category_code`, activeID.String)
		if e != nil {
			return loader.Diff{}, e
		}
		for hintRows.Next() {
			var h loader.Hint
			if e := hintRows.Scan(&h.GroupName, &h.CategoryCode, &h.Confidence, &h.Reviewed); e != nil {
				_ = hintRows.Close()
				return loader.Diff{}, e
			}
			oldHints[h.GroupName+"\x00"+h.CategoryCode] = h
		}
		if e := hintRows.Close(); e != nil {
			return loader.Diff{}, e
		}
		if e := hintRows.Err(); e != nil {
			return loader.Diff{}, e
		}
	}
	current := map[string]loader.Activity{}
	for _, a := range d.Activities {
		current[a.Code] = a
		if previous, ok := old[a.Code]; !ok {
			diff.Added = append(diff.Added, a.Code)
		} else if previous != a {
			diff.Changed = append(diff.Changed, a.Code)
		}
	}
	for code := range old {
		if _, ok := current[code]; !ok {
			diff.Removed = append(diff.Removed, code)
		}
	}
	currentHints := map[string]loader.Hint{}
	for _, h := range d.Hints {
		key := h.GroupName + "\x00" + h.CategoryCode
		currentHints[key] = h
		if previous, ok := oldHints[key]; !ok {
			diff.HintsAdded = append(diff.HintsAdded, h.GroupName+" / "+h.CategoryCode)
		} else if previous != h {
			diff.HintsChanged = append(diff.HintsChanged, h.GroupName+" / "+h.CategoryCode)
		}
	}
	for key, h := range oldHints {
		if _, ok := currentHints[key]; !ok {
			diff.HintsRemoved = append(diff.HintsRemoved, h.GroupName+" / "+h.CategoryCode)
		}
	}
	for _, codes := range [][]string{diff.Added, diff.Removed, diff.Changed, diff.HintsAdded, diff.HintsRemoved, diff.HintsChanged} {
		sort.Strings(codes)
	}
	return diff, nil
}
