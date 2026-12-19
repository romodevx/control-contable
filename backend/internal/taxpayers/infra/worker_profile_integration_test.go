//go:build integration

package infra_test

import (
	"context"
	"database/sql"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/platform/pgtest"
	"github.com/romodevx/control-contable/backend/internal/taxpayers/infra"
	"github.com/romodevx/control-contable/backend/internal/taxpayers/usecase"
)

func TestProfileStore_ReadsProfileAsWorkerButFullStoreIsDenied(t *testing.T) {
	db := pgtest.NewDatabase(t)
	e := newEnvOn(t, db, userA).wire(t)
	created, err := e.taxpayers.Create(t.Context(), userA, fisica(rfcFisica))
	require.NoError(t, err)

	worker, err := pgdb.NewTxManager(db.Connect(t, pgtest.RoleWorker))
	require.NoError(t, err)
	var found usecase.StoredTaxpayer
	var listed []usecase.StoredTaxpayer
	err = worker.ReadOnly(t.Context(), userA, func(ctx context.Context) error {
		var findErr error
		found, findErr = infra.NewProfileStore().Find(ctx, created.Taxpayer.ID, usecase.LockNone)
		if findErr != nil {
			return findErr
		}
		listed, findErr = infra.NewProfileStore().List(ctx, false)
		if findErr != nil {
			return findErr
		}
		_, findErr = (infra.Store{}).Find(ctx, created.Taxpayer.ID, usecase.LockNone)
		if findErr != nil {
			return findErr
		}
		_, findErr = (infra.Store{}).List(ctx, false)
		return findErr
	})
	require.NoError(t, err)
	assert.Equal(t, created.Taxpayer.ID, found.ID)
	assert.Len(t, listed, 1)

	err = worker.ReadOnly(t.Context(), userA, func(ctx context.Context) error {
		_, findErr := infra.NewStore().Find(ctx, created.Taxpayer.ID, usecase.LockNone)
		return findErr
	})
	require.Error(t, err, "full taxpayer columns are not granted to cc_worker")
}

func TestStore_DescriptionSurvivesCatalogRetirement(t *testing.T) {
	db := pgtest.NewDatabase(t)
	e := newEnvOn(t, db, userA).wire(t)
	owner := db.Connect(t, pgtest.RoleOwner)
	retireActiveCatalogs(t, owner)
	version := createAndActivateActivityCatalog(t, owner)

	in := fisica(rfcFisica)
	in.EconomicActivity = &usecase.EconomicActivityInput{Code: "999001", Label: "Actividad manual"}
	created, err := e.taxpayers.Create(t.Context(), userA, in)
	require.NoError(t, err)

	_, err = owner.ExecContext(t.Context(), `UPDATE economic_activity_catalogs SET status='retired' WHERE id=$1`, version)
	require.NoError(t, err)

	got, err := e.taxpayers.Get(t.Context(), userA, created.Taxpayer.ID)
	require.NoError(t, err)
	require.NotNil(t, got.EconomicActivity)
	assert.Equal(t, "Actividad sintética retirada", got.EconomicActivity.SATDescription)
}

func retireActiveCatalogs(t *testing.T, owner interface {
	QueryContext(context.Context, string, ...any) (*sql.Rows, error)
	ExecContext(context.Context, string, ...any) (sql.Result, error)
}) {
	t.Helper()
	rows, err := owner.QueryContext(t.Context(), `SELECT id FROM economic_activity_catalogs WHERE status='active'`)
	require.NoError(t, err)
	defer rows.Close()
	var ids []string
	for rows.Next() {
		var id string
		require.NoError(t, rows.Scan(&id))
		ids = append(ids, id)
	}
	require.NoError(t, rows.Err())
	for _, id := range ids {
		_, err = owner.ExecContext(t.Context(), `UPDATE economic_activity_catalogs SET status='retired' WHERE id=$1`, id)
		require.NoError(t, err)
	}
}

func createAndActivateActivityCatalog(t *testing.T, owner interface {
	QueryRowContext(context.Context, string, ...any) *sql.Row
	ExecContext(context.Context, string, ...any) (sql.Result, error)
}) string {
	t.Helper()
	var version string
	require.NoError(t, owner.QueryRowContext(t.Context(), `INSERT INTO economic_activity_catalogs
		(version,source_description,official_url,source_sha256,retrieved_at)
		VALUES ('2099.99','synthetic test catalog','https://sat.gob.mx/test',$1,'2099-01-01') RETURNING id`, strings.Repeat("a", 64)).Scan(&version))
	_, err := owner.ExecContext(t.Context(), `INSERT INTO economic_activities(catalog_version,code,group_name,subgroup_name,description)
		VALUES ($1,'999001','Prueba','Synthetic','Actividad sintética retirada')`, version)
	require.NoError(t, err)
	_, err = owner.ExecContext(t.Context(), `UPDATE economic_activity_catalogs SET status='approved',content_digest=$2,approved_at=now(),approved_by='TEST' WHERE id=$1`, version, strings.Repeat("b", 64))
	require.NoError(t, err)
	_, err = owner.ExecContext(t.Context(), `UPDATE economic_activity_catalogs SET status='active' WHERE id=$1`, version)
	require.NoError(t, err)
	return version
}
