//go:build integration

package postgres

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"os"
	"strconv"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	activitydomain "github.com/romodevx/control-contable/backend/internal/activitycatalog/domain"
	"github.com/romodevx/control-contable/backend/internal/activitycatalog/loader"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/migrations"
)

const activityTestUser = "0199d4a2-0000-7000-8000-00000000e915"

func TestMain(m *testing.M) { os.Exit(pgtest.Main(m, pgtest.WithMigrator(migrations.Up))) }

func TestCatalog_loadIdempotentlyAndRejectChangedContent(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	data := syntheticCatalog("2027.0")
	require.NoError(t, Load(t.Context(), owner, data))
	require.NoError(t, Load(t.Context(), owner, data))
	changed := syntheticCatalog("2027.0")
	changed.Activities[0].Description = "Preparación de alimentos"
	assert.ErrorIs(t, Load(t.Context(), owner, changed), ErrChangedVersion)
	var rows int
	require.NoError(t, owner.QueryRowContext(t.Context(), `SELECT count(*) FROM economic_activities a JOIN economic_activity_catalogs c ON c.id=a.catalog_version WHERE c.version='2027.0'`).Scan(&rows))
	assert.Equal(t, len(data.Activities), rows, "the idempotent reload and the rejected change leave the first load intact")
}

func TestCatalog_identicalApprovedReloadIsNoOp(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	data := syntheticCatalog("2027.2")
	require.NoError(t, Load(t.Context(), owner, data))
	digest, err := loader.ContentDigest(data)
	require.NoError(t, err)
	require.NoError(t, Lifecycle(t.Context(), owner, "approve", data.Manifest.Version, "CPA-TEST", digest))
	assert.NoError(t, Load(t.Context(), owner, data))
}

func TestCatalog_sqlNormalizationMatchesGo(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	inputs := []string{"Café", "Cafe\u0301", "Ñandú ÜBER", "NiÑo MIXTO", " Uno\tDOS\nTres  "}
	for _, input := range inputs {
		var normalized string
		require.NoError(t, owner.QueryRowContext(t.Context(), `SELECT activity_catalog_normalize($1)`, input).Scan(&normalized))
		assert.Equal(t, activitydomain.NormalizeText(input), normalized, "input %q", input)
	}
}

func TestCatalog_draftOnlyRowsAndLifecycleGuards(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	data := syntheticCatalog("2028.2")
	require.NoError(t, Load(t.Context(), owner, data))
	digest, err := loader.ContentDigest(data)
	require.NoError(t, err)
	require.NoError(t, Lifecycle(t.Context(), owner, "approve", data.Manifest.Version, "CPA-TEST", digest))
	for _, statement := range []string{
		`INSERT INTO economic_activities(catalog_version,code,group_name,subgroup_name,description) SELECT id,'101012','Agricultura','Cereales','prueba' FROM economic_activity_catalogs WHERE version='2028.2'`,
		`UPDATE economic_activities SET description='cambio' WHERE code='101010' AND catalog_version=(SELECT id FROM economic_activity_catalogs WHERE version='2028.2')`,
		`DELETE FROM economic_activities WHERE code='101010' AND catalog_version=(SELECT id FROM economic_activity_catalogs WHERE version='2028.2')`,
		`INSERT INTO activity_category_hints(catalog_version,group_name,category_code,confidence,reviewed) SELECT id,'Otro grupo','mercancia',.9,true FROM economic_activity_catalogs WHERE version='2028.2'`,
		`UPDATE activity_category_hints SET reviewed=false WHERE catalog_version=(SELECT id FROM economic_activity_catalogs WHERE version='2028.2')`,
		`DELETE FROM activity_category_hints WHERE catalog_version=(SELECT id FROM economic_activity_catalogs WHERE version='2028.2')`,
	} {
		_, err := owner.ExecContext(t.Context(), statement)
		assert.Error(t, err, "statement: %s", statement)
	}
	_, err = owner.ExecContext(t.Context(), `UPDATE economic_activity_catalogs SET content_digest=$2 WHERE version='2028.2'`, data.Manifest.Version, strings.Repeat("b", 64))
	assert.Error(t, err, "digest is write-once")
	_, err = owner.ExecContext(t.Context(), `UPDATE economic_activity_catalogs SET approved_by='OTHER' WHERE version='2028.2'`)
	assert.Error(t, err, "approval evidence is write-once")
	_, err = owner.ExecContext(t.Context(), `UPDATE economic_activity_catalogs SET approved_at=now() WHERE version='2028.2'`)
	assert.Error(t, err, "approval timestamp is write-once")
	_, err = owner.ExecContext(t.Context(), `UPDATE economic_activity_catalogs SET approval_note='changed' WHERE version='2028.2'`)
	assert.Error(t, err, "approval note is write-once")
	_, err = owner.ExecContext(t.Context(), `UPDATE economic_activity_catalogs SET status='draft' WHERE version='2028.2'`)
	assert.Error(t, err, "status transitions are forward-only")
}

func TestCatalog_approveRejectsTamperedRowsAndUnreviewedHints(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	data := syntheticCatalog("2028.3")
	require.NoError(t, Load(t.Context(), owner, data))
	digest, err := loader.ContentDigest(data)
	require.NoError(t, err)
	_, err = owner.ExecContext(t.Context(), `ALTER TABLE economic_activities DISABLE TRIGGER economic_activities_draft_write`)
	require.NoError(t, err)
	_, err = owner.ExecContext(t.Context(), `UPDATE economic_activities SET description='alterado' WHERE code='101010' AND catalog_version=(SELECT id FROM economic_activity_catalogs WHERE version='2028.3')`)
	require.NoError(t, err)
	_, err = owner.ExecContext(t.Context(), `ALTER TABLE economic_activities ENABLE TRIGGER economic_activities_draft_write`)
	require.NoError(t, err)
	assert.ErrorIs(t, Lifecycle(t.Context(), owner, "approve", data.Manifest.Version, "CPA-TEST", digest), ErrChangedVersion)

	unreviewed := syntheticCatalog("2028.4")
	unreviewed.Hints[0].Reviewed = false
	require.NoError(t, Load(t.Context(), owner, unreviewed))
	unreviewedDigest, err := loader.ContentDigest(unreviewed)
	require.NoError(t, err)
	assert.Error(t, Lifecycle(t.Context(), owner, "approve", unreviewed.Manifest.Version, "CPA-TEST", unreviewedDigest))
}

func TestCatalog_appSeesOnlyActiveCatalogRowsAndLoaderCannotWriteFreely(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	for _, version := range []string{"2029.1", "2029.2"} {
		data := syntheticCatalog(version)
		require.NoError(t, Load(t.Context(), owner, data))
		digest, err := loader.ContentDigest(data)
		require.NoError(t, err)
		require.NoError(t, Lifecycle(t.Context(), owner, "approve", version, "CPA-TEST", digest))
	}
	require.NoError(t, Lifecycle(t.Context(), owner, "activate", "2029.2", "", ""))
	app := db.Connect(t, pgtest.RoleApp)
	for _, expected := range []struct {
		table string
		count int
	}{{"economic_activity_catalogs", 1}, {"activity_category_hints", 1}} {
		var count int
		err := app.QueryRowContext(t.Context(), `SELECT count(*) FROM `+expected.table).Scan(&count)
		require.NoError(t, err)
		assert.Equal(t, expected.count, count, "cc_app visible rows in %s", expected.table)
	}
	txm, err := pgdb.NewTxManager(app)
	require.NoError(t, err)
	repo, err := NewRepository(activitydomain.MaxSearchResults)
	require.NoError(t, err)
	var results []activitydomain.Activity
	require.NoError(t, txm.ReadOnly(t.Context(), activityTestUser, func(ctx context.Context) error {
		var searchErr error
		results, searchErr = repo.TopN(ctx, "cultivo", 10)
		return searchErr
	}))
	require.Len(t, results, 2)
	assert.Equal(t, []string{"101010", "101011"}, []string{results[0].Code, results[1].Code}, "the application query returns only active-version activities")
	_, err = app.ExecContext(t.Context(), `DELETE FROM economic_activities`)
	assert.Error(t, err, "cc_app must not write")
	_, err = app.ExecContext(t.Context(), `INSERT INTO economic_activities(catalog_version,code,group_name,subgroup_name,description) SELECT id,'101099','G','S','no' FROM economic_activity_catalogs WHERE status='active'`)
	assert.Error(t, err, "cc_app cannot insert")
	_, err = app.ExecContext(t.Context(), `UPDATE economic_activities SET description='no'`)
	assert.Error(t, err, "cc_app cannot update")
	for _, statement := range []string{
		`DELETE FROM economic_activities`,
		`UPDATE economic_activities SET description='tamper'`,
		`UPDATE economic_activity_catalogs SET status='retired'`,
	} {
		loaderTx, beginErr := owner.BeginTx(t.Context(), nil)
		require.NoError(t, beginErr)
		_, err = loaderTx.ExecContext(t.Context(), `SET LOCAL ROLE cc_legal_loader`)
		require.NoError(t, err)
		_, err = loaderTx.ExecContext(t.Context(), statement)
		assert.Error(t, err, "loader write must be denied: %s", statement)
		require.NoError(t, loaderTx.Rollback())
	}
}

func TestCatalog_onlyOneVersionCanBeActive(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	for _, version := range []string{"2029.3", "2029.4"} {
		data := syntheticCatalog(version)
		require.NoError(t, Load(t.Context(), owner, data))
		digest, err := loader.ContentDigest(data)
		require.NoError(t, err)
		require.NoError(t, Lifecycle(t.Context(), owner, "approve", version, "CPA-TEST", digest))
	}
	require.NoError(t, Lifecycle(t.Context(), owner, "activate", "2029.3", "", ""))
	_, err := owner.ExecContext(t.Context(), `UPDATE economic_activity_catalogs SET status='active' WHERE version='2029.4'`)
	assert.Error(t, err, "partial unique index prevents two active catalogs")
}

func TestCatalog_approvedCatalogCanBeRetiredBeforeReplacement(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	data := syntheticCatalog("2029.5")
	require.NoError(t, Load(t.Context(), owner, data))
	digest, err := loader.ContentDigest(data)
	require.NoError(t, err)
	require.NoError(t, Lifecycle(t.Context(), owner, "approve", data.Manifest.Version, "CPA-TEST", digest))
	require.NoError(t, Lifecycle(t.Context(), owner, "retire", data.Manifest.Version, "", ""))
	var status string
	require.NoError(t, owner.QueryRowContext(t.Context(), `SELECT status FROM economic_activity_catalogs WHERE version=$1`, data.Manifest.Version).Scan(&status))
	assert.Equal(t, "retired", status)
}

func TestCatalog_hintCategoryForeignKey(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	data := syntheticCatalog("2027.1")
	data.Hints[0].CategoryCode = "not_a_real_category"
	err := Load(t.Context(), owner, data)
	require.Error(t, err)
	var count int
	require.NoError(t, owner.QueryRowContext(t.Context(), `SELECT count(*) FROM economic_activity_catalogs WHERE version='2027.1'`).Scan(&count))
	assert.Zero(t, count, "failed hint FK rolls back the entire load transaction")
}

func TestCatalog_digestGatesApprovalAndLifecycleIsForwardOnly(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	data := syntheticCatalog("2028.0")
	digest, err := loader.ContentDigest(data)
	require.NoError(t, err)
	require.NoError(t, Load(t.Context(), owner, data))
	assert.ErrorIs(t, Lifecycle(t.Context(), owner, "approve", "2028.0", "CPA-TEST", strings.Repeat("a", 64)), ErrDigestMismatch)
	require.NoError(t, Lifecycle(t.Context(), owner, "approve", "2028.0", "CPA-TEST", digest))
	require.NoError(t, Lifecycle(t.Context(), owner, "activate", "2028.0", "", ""))
	require.NoError(t, Lifecycle(t.Context(), owner, "verify", "2028.0", "", ""))
	_, err = owner.ExecContext(t.Context(), `UPDATE economic_activity_catalogs SET status='draft' WHERE version='2028.0'`)
	require.Error(t, err)
}

func TestCatalog_grantsRLSAndActiveOnlySearch(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	for _, v := range []string{"2026.0", "2027.0"} {
		data := syntheticCatalog(v)
		require.NoError(t, Load(t.Context(), owner, data))
		digest, err := loader.ContentDigest(data)
		require.NoError(t, err)
		require.NoError(t, Lifecycle(t.Context(), owner, "approve", v, "CPA-TEST", digest))
		require.NoError(t, Lifecycle(t.Context(), owner, "activate", v, "", ""))
	}
	var appSelect, appInsert, loaderUsers bool
	require.NoError(t, owner.QueryRowContext(t.Context(), `SELECT has_table_privilege('cc_app','economic_activities','SELECT'),has_table_privilege('cc_app','economic_activities','INSERT'),has_table_privilege('cc_legal_loader','users','SELECT')`).Scan(&appSelect, &appInsert, &loaderUsers))
	assert.True(t, appSelect)
	assert.False(t, appInsert)
	assert.False(t, loaderUsers)
	loaderTx, err := owner.BeginTx(t.Context(), nil)
	require.NoError(t, err)
	_, err = loaderTx.ExecContext(t.Context(), `SET LOCAL ROLE cc_legal_loader`)
	require.NoError(t, err)
	var userRows int
	assert.Error(t, loaderTx.QueryRowContext(t.Context(), `SELECT count(*) FROM users`).Scan(&userRows), "loader cannot read user data")
	require.NoError(t, loaderTx.Rollback())
	app := db.Connect(t, pgtest.RoleApp)
	txm, err := pgdb.NewTxManager(app)
	require.NoError(t, err)
	repo, err := NewRepository(activitydomain.MaxSearchResults)
	require.NoError(t, err)
	var results []activitydomain.Activity
	require.NoError(t, txm.ReadOnly(t.Context(), activityTestUser, func(ctx context.Context) error {
		var e error
		results, e = repo.TopN(ctx, "café y cultivo", 10)
		return e
	}))
	require.Len(t, results, 2)
	assert.Equal(t, "101010", results[0].Code)
	assert.Equal(t, "101011", results[1].Code)
	var first, second activitydomain.ActivityPage
	require.NoError(t, txm.ReadOnly(t.Context(), activityTestUser, func(ctx context.Context) error {
		var e error
		first, e = repo.SearchPage(ctx, "café y cultivo", "", 1)
		return e
	}))
	require.Len(t, first.Items, 1)
	require.NotEmpty(t, first.NextCursor)
	require.NoError(t, txm.ReadOnly(t.Context(), activityTestUser, func(ctx context.Context) error {
		var e error
		second, e = repo.SearchPage(ctx, "café y cultivo", first.NextCursor, 1)
		return e
	}))
	require.Len(t, second.Items, 1)
	assert.Equal(t, []string{"101010", "101011"}, []string{first.Items[0].Code, second.Items[0].Code}, "equal FTS ranks continue by code")
	var empty activitydomain.ActivityPage
	require.NoError(t, txm.ReadOnly(t.Context(), activityTestUser, func(ctx context.Context) error {
		var e error
		empty, e = repo.SearchPage(ctx, "", "", 1)
		return e
	}))
	assert.Equal(t, "101010", empty.Items[0].Code, "empty queries use code order")
}

// The planner may prefer a sequential scan on a small fixture; disabling it proves
// the GIN index is usable for the query shape, not selected without planner pressure.
func TestCatalog_searchUsesGINIndex(t *testing.T) {
	db := pgtest.NewDatabase(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	data := syntheticCatalog("2029.0")
	data.Activities[0].Description = "cultivo de maíz y producción agrícola"
	require.NoError(t, Load(t.Context(), owner, data))
	digest, err := loader.ContentDigest(data)
	require.NoError(t, err)
	require.NoError(t, Lifecycle(t.Context(), owner, "approve", "2029.0", "CPA-TEST", digest))
	require.NoError(t, Lifecycle(t.Context(), owner, "activate", "2029.0", "", ""))
	// Plan-shape fixture only: bulk filler rows in the active catalog, written by the owner
	// with the draft-only trigger briefly disabled (a real catalog is loaded as a draft).
	_, err = owner.ExecContext(t.Context(), `ALTER TABLE economic_activities DISABLE TRIGGER economic_activities_draft_write`)
	require.NoError(t, err)
	_, err = owner.ExecContext(t.Context(), `INSERT INTO economic_activities(catalog_version,code,group_name,subgroup_name,description,includes) SELECT catalog_version, lpad(n::text,6,'0'),group_name,subgroup_name,'actividad sin coincidencias '||n,'' FROM economic_activities CROSS JOIN generate_series(1,10000) n WHERE code='101010'`)
	require.NoError(t, err)
	_, err = owner.ExecContext(t.Context(), `ALTER TABLE economic_activities ENABLE TRIGGER economic_activities_draft_write`)
	require.NoError(t, err)
	_, err = owner.ExecContext(t.Context(), `ANALYZE economic_activity_catalogs,economic_activities`)
	require.NoError(t, err)
	app := db.Connect(t, pgtest.RoleApp)
	var setting string
	require.NoError(t, app.QueryRowContext(t.Context(), `SELECT set_config('enable_seqscan','off',false)`).Scan(&setting))
	var activeRows int
	require.NoError(t, app.QueryRowContext(t.Context(), `SELECT count(*) FROM economic_activities`).Scan(&activeRows))
	assert.Equal(t, 10002, activeRows, "fixture row count is visible through cc_app RLS")
	var lines []string
	rows, err := app.QueryContext(t.Context(), `EXPLAIN (ANALYZE, BUFFERS) `+numberedPlaceholders(activitySearchStatement), "cultivo", "cultivo", 10)
	require.NoError(t, err)
	defer rows.Close()
	for rows.Next() {
		var line string
		require.NoError(t, rows.Scan(&line))
		lines = append(lines, line)
	}
	require.NoError(t, rows.Err())
	assert.Contains(t, strings.Join(lines, "\n"), "economic_activities_tsv_gin")
}

func syntheticCatalog(version string) loader.Dataset {
	source := []byte("synthetic activity source")
	hash := sha256.Sum256(source)
	return loader.Dataset{
		Manifest: loader.Manifest{Version: version, SourceDescription: "synthetic fixture", OfficialURL: "https://www.sat.gob.mx/anexo6.pdf", SourceSHA256: hex.EncodeToString(hash[:]), RetrievedAt: "2026-12-19"},
		Activities: []loader.Activity{
			{Code: "101010", GroupName: "Agricultura", SubgroupName: "Cultivo de cereales", Description: "Cultivo de café", Includes: "producción agrícola"},
			{Code: "101011", GroupName: "Agricultura", SubgroupName: "Cultivo de cereales", Description: "Cultivo industrial", Includes: ""},
		},
		Hints:  []loader.Hint{{GroupName: "Agricultura", CategoryCode: "mercancia", Confidence: .9, Reviewed: true}},
		Source: source,
	}
}

// numberedPlaceholders turns the repository's `?` placeholders into $1..$n for database/sql.
func numberedPlaceholders(statement string) string {
	var b strings.Builder
	n := 0
	for _, r := range statement {
		if r == '?' {
			n++
			b.WriteString("$" + strconv.Itoa(n))
			continue
		}
		b.WriteRune(r)
	}
	return b.String()
}
