//go:build integration

package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/adapter/http/contracttest"
	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	"github.com/romodevx/control-contable/backend/internal/platform/flags/flagtest"
)

const activityTestRFC = "GOMA800101AB6"

func TestContract_taxpayerActivityAndEconomicActivityCatalog(t *testing.T) {
	c := contracttest.Load(t)
	env := newContractEnv(t, pingOK{})
	env.apply(t, []string{"module_auth", "module_taxpayers", "module_activity"}, flagtest.Static{
		"module_auth": true, "module_taxpayers": true, "module_activity": true,
	})
	seedContractActivity(t, env)
	token := env.signUp(t, signUpEmail, acceptableSample).Tokens.AccessToken
	create := func(activity string) string {
		return fmt.Sprintf(`{"person_type":"fisica","rfc":%q,"display_name":"Ana","regimes":[{"regime_code":"612"}],"economic_activity":%s}`, activityTestRFC, activity)
	}

	list := c.ServeOp(t, contracttest.Op("listEconomicActivities"), env.handler, env.send(http.MethodGet, "/v1/economic-activities?limit=1", "", token))
	require.Equal(t, http.StatusOK, list.Code, list.Body.String())
	var page gen.EconomicActivityPage
	require.NoError(t, json.Unmarshal(list.Body.Bytes(), &page))
	require.Len(t, page.Items, 1)
	assert.Equal(t, "999001", page.Items[0].Code)
	require.NotNil(t, page.NextCursor)
	next := c.ServeOp(t, contracttest.Op("listEconomicActivities"), env.handler, env.send(http.MethodGet, "/v1/economic-activities?limit=1&cursor="+*page.NextCursor, "", token))
	require.Equal(t, http.StatusOK, next.Code, next.Body.String())
	require.NoError(t, json.Unmarshal(next.Body.Bytes(), &page))
	require.Len(t, page.Items, 1)
	assert.Equal(t, "999002", page.Items[0].Code)

	created := c.ServeOp(t, contracttest.Op("createTaxpayer"), env.handler, env.send(http.MethodPost, "/v1/taxpayers", create(`{"code":"999001","label":"Servicios profesionales"}`), token))
	require.Equal(t, http.StatusCreated, created.Code, created.Body.String())
	payload := decodeTaxpayer(t, created)
	require.NotNil(t, payload.EconomicActivity)
	assert.Equal(t, "999001", payload.EconomicActivity.Code)
	assert.Equal(t, "manual", string(payload.EconomicActivity.Source))
	id := payload.Id.String()

	get := c.ServeOp(t, contracttest.Op("getTaxpayer"), env.handler, env.send(http.MethodGet, "/v1/taxpayers/"+id, "", token))
	require.Equal(t, http.StatusOK, get.Code, get.Body.String())
	assert.Equal(t, "999001", decodeTaxpayer(t, get).EconomicActivity.Code)

	unknown := c.ServeOp(t, contracttest.Op("createTaxpayer"), env.handler, env.send(http.MethodPost, "/v1/taxpayers", create(`{"code":"999999","label":"Otro"}`), token))
	require.Equal(t, http.StatusUnprocessableEntity, unknown.Code, unknown.Body.String())
	assert.Contains(t, details(t, unknown), "economic_activity.code/unknown_or_retired_activity")

	spoofSource := c.ServeOp(t, contracttest.Op("createTaxpayer"), env.handler, env.send(http.MethodPost, "/v1/taxpayers", create(`{"code":"999001","label":"Servicios","source":"ai"}`), token))
	require.Equal(t, http.StatusBadRequest, spoofSource.Code, spoofSource.Body.String())
	spoofPatchSource := c.ServeOp(t, contracttest.Op("updateTaxpayer"), env.handler, env.send(http.MethodPatch, "/v1/taxpayers/"+id, `{"economic_activity":{"code":"999001","label":"Servicios","source":"ai"}}`, token))
	require.Equal(t, http.StatusBadRequest, spoofPatchSource.Code, spoofPatchSource.Body.String())

	patched := c.ServeOp(t, contracttest.Op("updateTaxpayer"), env.handler, env.send(http.MethodPatch, "/v1/taxpayers/"+id, `{"economic_activity":null}`, token))
	require.Equal(t, http.StatusOK, patched.Code, patched.Body.String())
	assert.Nil(t, decodeTaxpayer(t, patched).EconomicActivity)

	patched = c.ServeOp(t, contracttest.Op("updateTaxpayer"), env.handler, env.send(http.MethodPatch, "/v1/taxpayers/"+id, `{"economic_activity":{"code":"999001","label":"Servicios"}}`, token))
	require.Equal(t, http.StatusOK, patched.Code, patched.Body.String())

	_, err := env.store.SetEnabled(t.Context(), "module_activity", false)
	require.NoError(t, err)
	env.flags.Invalidate()
	offCreate := c.ServeOp(t, contracttest.Op("createTaxpayer"), env.handler, env.send(http.MethodPost, "/v1/taxpayers", create(`{"code":"999001","label":"Servicios"}`), token))
	require.Equal(t, http.StatusBadRequest, offCreate.Code, offCreate.Body.String())
	assert.Contains(t, details(t, offCreate), "economic_activity/module_disabled")
	offPatch := c.ServeOp(t, contracttest.Op("updateTaxpayer"), env.handler, env.send(http.MethodPatch, "/v1/taxpayers/"+id, `{"economic_activity":null}`, token))
	require.Equal(t, http.StatusBadRequest, offPatch.Code, offPatch.Body.String())
	assert.Contains(t, details(t, offPatch), "economic_activity/module_disabled")
	offGet := c.ServeOp(t, contracttest.Op("getTaxpayer"), env.handler, env.send(http.MethodGet, "/v1/taxpayers/"+id, "", token))
	require.Equal(t, http.StatusOK, offGet.Code, offGet.Body.String())
	assert.Nil(t, decodeTaxpayer(t, offGet).EconomicActivity)
	offList := c.ServeOp(t, contracttest.Op("listEconomicActivities"), env.handler, env.send(http.MethodGet, "/v1/economic-activities", "", token))
	assert.Equal(t, http.StatusNotFound, offList.Code)
}

func seedContractActivity(t *testing.T, env contractEnv) {
	t.Helper()
	var catalogID string
	require.NoError(t, env.owner.QueryRowContext(t.Context(), `INSERT INTO economic_activity_catalogs
		(version,source_description,official_url,source_sha256,retrieved_at)
		VALUES ('2099.2','synthetic contract catalog','https://sat.gob.mx/test',$1,'2026-12-19') RETURNING id`, strings.Repeat("c", 64)).Scan(&catalogID))
	_, err := env.owner.ExecContext(t.Context(), `INSERT INTO economic_activities(catalog_version,code,group_name,subgroup_name,description)
		VALUES ($1,'999001','Servicios','Profesionales','Servicios profesionales y técnicos'),
		($1,'999002','Servicios','Profesionales','Servicios personales y otros')`, catalogID)
	require.NoError(t, err)
	_, err = env.owner.ExecContext(t.Context(), `UPDATE economic_activity_catalogs SET status='approved',content_digest=$2,approved_at=now(),approved_by='TEST' WHERE id=$1`, catalogID, strings.Repeat("d", 64))
	require.NoError(t, err)
	_, err = env.owner.ExecContext(t.Context(), `UPDATE economic_activity_catalogs SET status='active' WHERE id=$1`, catalogID)
	require.NoError(t, err)
}
