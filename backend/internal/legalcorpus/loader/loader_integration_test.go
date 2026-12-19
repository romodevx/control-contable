//go:build integration

package loader_test

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"os"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/adapter/postgres"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/domain"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/infra/postgresprobe"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/ingest"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/loader"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/probe"
	"github.com/romodevx/control-contable/backend/internal/legalcorpus/refs"
	legalsources "github.com/romodevx/control-contable/backend/internal/legalcorpus/sources"
	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/migrations"
)

func TestMain(m *testing.M) { os.Exit(pgtest.Main(m, pgtest.WithMigrator(migrations.Up))) }

func TestLoadLifecycleStartupAndLoaderPermissions(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	dataset := integrationDataset()
	require.NoError(t, postgres.Load(t.Context(), owner, dataset))
	var storedConfidence string
	require.NoError(t, owner.QueryRowContext(t.Context(), `SELECT confidence FROM rule_legal_refs WHERE corpus_version_id=(SELECT id FROM corpus_versions WHERE version='2027.0')`).Scan(&storedConfidence))
	assert.Equal(t, refs.Confidence, storedConfidence, "low confidence is persisted per ref row")
	require.NoError(t, postgres.Load(t.Context(), owner, dataset), "same data is idempotent")
	changedDraft := integrationDatasetChanged()
	changedDraft.Manifest.Version = "2027.0"
	err := postgres.Load(t.Context(), owner, changedDraft)
	require.ErrorContains(t, err, "different content")
	var count int
	require.NoError(t, owner.QueryRowContext(t.Context(), "SELECT count(*) FROM corpus_passages").Scan(&count))
	assert.Equal(t, 1, count)

	bad := integrationDataset()
	bad.Passages[0].SHA256 = hashText("wrong")
	err = postgres.Load(t.Context(), owner, bad)
	require.ErrorContains(t, err, "sha256 mismatch")
	var versions int
	require.NoError(t, owner.QueryRowContext(t.Context(), "SELECT count(*) FROM corpus_versions WHERE version='2027.1'").Scan(&versions))
	assert.Zero(t, versions, "failed validation leaves no version behind")
	tampered := integrationDataset()
	tampered.Manifest.Version = "2027.4"
	tampered.Passages[0].Text = "Artículo 1: texto alterado con hash recalculado."
	tampered.Passages[0].NormalizedText = domain.NormalizeText(tampered.Passages[0].Text)
	tampered.Passages[0].SHA256 = hashText(tampered.Passages[0].Text)
	err = postgres.Load(t.Context(), owner, tampered)
	require.ErrorContains(t, err, "source-derived passage")
	require.NoError(t, owner.QueryRowContext(t.Context(), "SELECT count(*) FROM corpus_versions WHERE version='2027.4'").Scan(&versions))
	assert.Zero(t, versions, "rehashed passage tampering is rejected before database writes")
	badURL := integrationDataset()
	badURL.Manifest.Documents[0].OfficialURL = "https://dof.gob.mx.evil.example/lisr"
	assert.ErrorContains(t, loader.ValidateDataset(badURL), "not allow-listed")

	status := probe.CheckStartup(t.Context(), postgresprobe.New(db.Connect(t, pgtest.RoleApp)), 2027, true)
	assert.Equal(t, "corpus_missing", status.Reason)
	digest, err := loader.ContentDigest(dataset)
	require.NoError(t, err)
	require.ErrorContains(t, postgres.Lifecycle(t.Context(), owner, "approve", "2027.0", "CPA-ref-2027", postgres.LifecycleOptions{ContentDigest: digest}),
		"low-confidence", "draft rule refs block approval without the explicit flag")
	require.ErrorContains(t, postgres.Lifecycle(t.Context(), owner, "approve", "2027.0", "CPA-ref-2027", postgres.LifecycleOptions{AllowLowConfidence: true, ContentDigest: strings.Repeat("0", 64)}), "does not match stored")
	require.NoError(t, postgres.Lifecycle(t.Context(), owner, "approve", "2027.0", " CPA-ref-2027 ", postgres.LifecycleOptions{AllowLowConfidence: true, ContentDigest: digest}))
	var approvalNote string
	require.NoError(t, owner.QueryRowContext(t.Context(), "SELECT approval_note FROM corpus_versions WHERE version='2027.0'").Scan(&approvalNote))
	assert.Contains(t, approvalNote, "explicit override")
	_, err = owner.ExecContext(t.Context(), "UPDATE corpus_versions SET approval_note='changed' WHERE version='2027.0'")
	assert.ErrorContains(t, err, "approval metadata is immutable")
	_, err = owner.ExecContext(t.Context(), "UPDATE corpus_versions SET approved_by='changed' WHERE version='2027.0'")
	assert.ErrorContains(t, err, "approval metadata is immutable")
	_, err = owner.ExecContext(t.Context(), "UPDATE corpus_versions SET approved_at=now() + interval '1 second' WHERE version='2027.0'")
	assert.ErrorContains(t, err, "approval metadata is immutable")
	_, err = owner.ExecContext(t.Context(), "UPDATE corpus_versions SET content_digest=repeat('0',64) WHERE version='2027.0'")
	assert.ErrorContains(t, err, "content digest is immutable")
	require.NoError(t, postgres.Lifecycle(t.Context(), owner, "activate", "2027.0", "", postgres.LifecycleOptions{}))
	status = probe.CheckStartup(t.Context(), postgresprobe.New(db.Connect(t, pgtest.RoleApp)), 2027, true)
	assert.Empty(t, status.Reason)

	draft := integrationDataset()
	draft.Manifest.Version = "2027.2"
	require.NoError(t, postgres.Load(t.Context(), owner, draft))
	var activeRefCount, draftRefCount int
	require.NoError(t, owner.QueryRowContext(t.Context(), `SELECT count(*) FROM rule_legal_refs r JOIN corpus_versions v ON v.id=r.corpus_version_id WHERE v.version='2027.0'`).Scan(&activeRefCount))
	require.NoError(t, owner.QueryRowContext(t.Context(), `SELECT count(*) FROM rule_legal_refs r JOIN corpus_versions v ON v.id=r.corpus_version_id WHERE v.version='2027.2'`).Scan(&draftRefCount))
	assert.Equal(t, 1, activeRefCount, "loading a new draft leaves active refs untouched")
	assert.Equal(t, 1, draftRefCount, "new draft receives its own refs")
	require.NoError(t, postgres.Load(t.Context(), owner, draft), "same draft can be reloaded idempotently")
	app := db.Connect(t, pgtest.RoleApp)
	var draftVisible int
	require.NoError(t, app.QueryRowContext(t.Context(), "SELECT count(*) FROM corpus_versions WHERE version='2027.2'").Scan(&draftVisible))
	assert.Zero(t, draftVisible, "cc_app cannot read draft corpus versions")
	for _, query := range []string{
		"SELECT count(*) FROM corpus_documents d JOIN corpus_versions v ON v.id=d.corpus_version_id WHERE v.version='2027.2'",
		"SELECT count(*) FROM corpus_passages p JOIN corpus_documents d ON d.id=p.document_id JOIN corpus_versions v ON v.id=d.corpus_version_id WHERE v.version='2027.2'",
		"SELECT count(*) FROM rule_legal_refs r JOIN corpus_versions v ON v.id=r.corpus_version_id WHERE v.version='2027.2'",
	} {
		require.NoError(t, app.QueryRowContext(t.Context(), query).Scan(&draftVisible))
		assert.Zero(t, draftVisible, "cc_app cannot read draft child rows: %s", query)
	}
	// The passages policy is USING (true) by design (GIN index under RLS, see the hardening
	// migration): a direct read sees draft passages; every app read joins the filtered tables.
	require.NoError(t, app.QueryRowContext(t.Context(), "SELECT count(*) FROM corpus_passages").Scan(&draftVisible))
	assert.Equal(t, 2, draftVisible, "documented exposure: direct passage reads are unfiltered")
	require.NoError(t, owner.QueryRowContext(t.Context(), `SELECT count(*) FROM rule_legal_refs r JOIN corpus_versions v ON v.id=r.corpus_version_id WHERE v.version='2027.0'`).Scan(&activeRefCount))
	assert.Equal(t, 1, activeRefCount, "idempotent draft reload does not delete active refs")
	loaderTx, err := owner.BeginTx(t.Context(), nil)
	require.NoError(t, err)
	_, err = loaderTx.ExecContext(t.Context(), "SET LOCAL ROLE cc_legal_loader")
	require.NoError(t, err)
	_, err = loaderTx.ExecContext(t.Context(), "UPDATE corpus_versions SET status='approved',approved_at=now(),approved_by='fake' WHERE version='2027.2'")
	var permissionErr *pgconn.PgError
	require.Error(t, err, "loader cannot approve a draft")
	require.True(t, errors.As(err, &permissionErr), "expected PostgreSQL permission error, got %T: %v", err, err)
	assert.Equal(t, "42501", permissionErr.Code)
	assert.NoError(t, loaderTx.Rollback())
	loaderTx, err = owner.BeginTx(t.Context(), nil)
	require.NoError(t, err)
	_, err = loaderTx.ExecContext(t.Context(), "SET LOCAL ROLE cc_legal_loader")
	require.NoError(t, err)
	_, err = loaderTx.ExecContext(t.Context(), `INSERT INTO corpus_documents
		(corpus_version_id,code,publisher,dof_date,effective_from,official_url,source_sha256,retrieved_at)
		SELECT id,'CFF','DOF','2026-12-01','2027-01-01','https://www.dof.gob.mx/cff',repeat('a',64),now()
		FROM corpus_versions WHERE version='2027.0'`)
	assert.ErrorContains(t, err, "documents may only be written while their corpus version is draft")
	assert.NoError(t, loaderTx.Rollback())

	rollback := integrationDataset()
	rollback.Manifest.Version = "2027.3"
	rollback.Passages = append(rollback.Passages, loader.Passage{DocumentCode: "LISR", Passage: ingest.Passage{
		Key: "LISR:2", Reference: "Artículo 2", Ordinal: 1, Text: "Artículo 2: Texto adicional.",
		NormalizedText: domain.NormalizeText("Artículo 2: Texto adicional."), SHA256: hashText("Artículo 2: Texto adicional."),
	}})
	rollback.Manifest.Documents[0].PassageCount = 2
	err = postgres.Load(t.Context(), owner, rollback)
	require.Error(t, err, "duplicate ordinal should fail after the draft and first passage are inserted")
	for _, query := range []string{
		"SELECT count(*) FROM corpus_versions WHERE version='2027.3'",
		"SELECT count(*) FROM corpus_documents d JOIN corpus_versions v ON v.id=d.corpus_version_id WHERE v.version='2027.3'",
		"SELECT count(*) FROM corpus_passages p JOIN corpus_documents d ON d.id=p.document_id JOIN corpus_versions v ON v.id=d.corpus_version_id WHERE v.version='2027.3'",
	} {
		var remaining int
		require.NoError(t, owner.QueryRowContext(t.Context(), query).Scan(&remaining))
		assert.Zero(t, remaining, "failed load must roll back all rows: %s", query)
	}

	diffData := integrationDatasetChanged()
	diffData.RuleRefs[0].Keys = []string{"LISR:2"}
	diff, err := postgres.CompareActive(t.Context(), owner, diffData)
	require.NoError(t, err)
	assert.Equal(t, []string{"LISR:2"}, diff.Added)
	assert.Equal(t, []string{"LISR:1"}, diff.Changed)
	assert.Empty(t, diff.Removed)
	assert.Equal(t, []string{"612/fisica/papeleria/LISR:2"}, diff.RefsAdded)
	assert.Equal(t, []string{"612/fisica/papeleria/LISR:1"}, diff.RefsRemoved)
	// Reference and ordinal now derive from the pinned source, so a metadata-only change
	// cannot pass validation; ComparePassages' unit test covers that diff branch.
}

func TestVerifyRuleRefsArticlePrefixAndUnknownArticle(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	dataset := integrationDataset()
	dataset.RuleRefs = []refs.Entry{{RegimeCode: "612", PersonType: "fisica", Category: "papeleria", Keys: []string{"LISR:1", "LISR:999"}, BasisText: "LISR art. 1, 999", Confidence: refs.Confidence, Source: refs.SourceDescription}}
	require.NoError(t, postgres.Load(t.Context(), owner, dataset))
	var refCount int
	require.NoError(t, owner.QueryRowContext(t.Context(), "SELECT count(*) FROM rule_legal_refs WHERE corpus_version_id=(SELECT id FROM corpus_versions WHERE version='2027.0') AND category_code='papeleria'").Scan(&refCount))
	assert.Equal(t, 2, refCount, "rule refs are written in the corpus transaction")
	unresolved, err := postgres.VerifyRefs(t.Context(), owner, "2027.0")
	require.NoError(t, err)
	require.Len(t, unresolved, 1)
	assert.Contains(t, unresolved[0], "LISR:999")
}

func TestLoaderHasNoPrivilegesOutsideCorpusTablesOrRoleMembership(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	rows, err := owner.QueryContext(t.Context(), `SELECT c.relname,
		has_table_privilege('cc_legal_loader', c.oid, 'SELECT,INSERT,UPDATE,DELETE') OR
		has_any_column_privilege('cc_legal_loader', c.oid, 'SELECT,INSERT,UPDATE,REFERENCES')
		FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
		WHERE n.nspname='public' AND c.relkind IN ('r','p','v','m','f')
		ORDER BY c.relname`)
	require.NoError(t, err)
	defer rows.Close()
	// The loader also writes the public economic-activity reference catalog (LG-2.1).
	allowed := map[string]bool{
		"corpus_versions": true, "corpus_documents": true, "corpus_passages": true, "rule_legal_refs": true,
		"economic_activity_catalogs": true, "economic_activities": true, "activity_category_hints": true,
	}
	for rows.Next() {
		var name string
		var hasPrivilege bool
		require.NoError(t, rows.Scan(&name, &hasPrivilege))
		if !allowed[name] {
			assert.False(t, hasPrivilege, "loader privilege on unrelated public table %s", name)
		}
	}
	require.NoError(t, rows.Err())
	var memberships int
	require.NoError(t, owner.QueryRowContext(t.Context(), "SELECT count(*) FROM pg_catalog.pg_auth_members WHERE member='cc_legal_loader'::regrole").Scan(&memberships))
	assert.Zero(t, memberships)
	var inherits bool
	require.NoError(t, owner.QueryRowContext(t.Context(), "SELECT rolinherit FROM pg_catalog.pg_roles WHERE rolname='cc_legal_loader'").Scan(&inherits))
	assert.False(t, inherits, "loader does not inherit privileges")
}

func TestPassageHashConstraintMatchesGoSHA256(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	dataset := integrationDataset()
	require.NoError(t, postgres.Load(t.Context(), owner, dataset))
	_, err := owner.ExecContext(t.Context(), `UPDATE corpus_passages SET content_sha256=$1`, strings.Repeat("0", 64))
	require.Error(t, err, "database rejects a hash that differs from sha256([]byte(text))")
	_, err = owner.ExecContext(t.Context(), `UPDATE corpus_passages SET content_sha256=$1 WHERE text=$2`, legalsources.TextSHA256(dataset.Passages[0].Text), dataset.Passages[0].Text)
	require.NoError(t, err)
}

func TestApproveAlwaysRequiresStoredRefsToResolve(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	dataset := integrationDataset()
	dataset.Manifest.Version = "2028.0"
	dataset.RuleRefs[0].Keys = []string{"LISR:2"}
	require.NoError(t, postgres.Load(t.Context(), owner, dataset))
	digest, err := loader.ContentDigest(dataset)
	require.NoError(t, err)
	err = postgres.Lifecycle(t.Context(), owner, "approve", "2028.0", "CPA-ref-2028", postgres.LifecycleOptions{AllowLowConfidence: true, ContentDigest: digest})
	require.ErrorContains(t, err, "unresolved rule refs", "confidence override must not skip resolution")

	empty := integrationDataset()
	empty.Manifest.Version = "2029.0"
	empty.RuleRefs = []refs.Entry{}
	require.NoError(t, postgres.Load(t.Context(), owner, empty))
	digest, err = loader.ContentDigest(empty)
	require.NoError(t, err)
	err = postgres.Lifecycle(t.Context(), owner, "approve", "2029.0", "CPA-ref-2029", postgres.LifecycleOptions{AllowLowConfidence: true, ContentDigest: digest})
	require.ErrorContains(t, err, "zero rule refs", "confidence override cannot approve an empty map")
	_, err = postgres.VerifyRefs(t.Context(), owner, "2029.0")
	require.ErrorContains(t, err, "zero rule refs", "verification rejects an empty ref set")
}

func integrationDataset() loader.Dataset {
	text := "Artículo 1: Deducción estrictamente indispensable."
	source := []byte(text)
	return loader.Dataset{Manifest: ingest.Manifest{Version: "2027.0", Documents: []ingest.DocumentManifest{{Code: "LISR", Publisher: "DOF", OfficialURL: "https://www.dof.gob.mx/lisr", DOFDate: "2026-12-01", EffectiveFrom: "2027-01-01", RetrievedAt: "2026-12-02T00:00:00Z", SHA256: hashBytes(source), PassageCount: 1}}}, Sources: map[string][]byte{"LISR": source}, Passages: []loader.Passage{{DocumentCode: "LISR", Passage: ingest.Passage{Key: "LISR:1", Reference: "Artículo 1", Ordinal: 1, Text: text, NormalizedText: "articulo 1: deduccion estrictamente indispensable.", SHA256: hashText(text)}}}, RuleRefs: []refs.Entry{{RegimeCode: "612", PersonType: "fisica", Category: "papeleria", Keys: []string{"LISR:1"}, BasisText: "LISR art. 1", Confidence: refs.Confidence, Source: refs.SourceDescription}}}
}

func integrationDatasetChanged() loader.Dataset {
	dataset := integrationDataset()
	dataset.Passages = append(dataset.Passages, loader.Passage{DocumentCode: "LISR", Passage: ingest.Passage{Key: "LISR:2", Reference: "Artículo 2", Ordinal: 2, Text: "Artículo 2: Texto modificado.", NormalizedText: "articulo 2: texto modificado.", SHA256: hashText("Artículo 2: Texto modificado.")}})
	dataset.Manifest.Documents[0].PassageCount = 2
	dataset.Passages[0].Text = "Artículo 1: Texto cambiado."
	dataset.Passages[0].NormalizedText = "articulo 1: texto cambiado."
	dataset.Passages[0].SHA256 = hashText(dataset.Passages[0].Text)
	// Keep the dataset consistent with its own source so it passes source re-derivation
	// and reaches the "different content for an existing version" check.
	source := []byte("Artículo 1: Texto cambiado.\nArtículo 2: Texto modificado.")
	dataset.Sources = map[string][]byte{"LISR": source}
	dataset.Manifest.Documents[0].SHA256 = hashBytes(source)
	return dataset
}

func hashText(text string) string   { return hashBytes([]byte(text)) }
func hashBytes(value []byte) string { hash := sha256.Sum256(value); return hex.EncodeToString(hash[:]) }
