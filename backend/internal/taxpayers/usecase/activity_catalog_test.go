package usecase_test

import (
	"context"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/taxpayers/usecase"
)

type fakeActivityPages struct {
	sawUser string
	err     error
}

func (f *fakeActivityPages) SearchPage(ctx context.Context, _, _ string, _ int) (usecase.EconomicActivityCatalogPage, error) {
	f.sawUser, _ = ctx.Value(userKey{}).(string)
	return usecase.EconomicActivityCatalogPage{Items: []usecase.EconomicActivityCatalogItem{{Code: "999001"}}}, f.err
}

func TestActivityCatalog_listRunsTheSearchInsideAReadOnlyUserTransaction(t *testing.T) {
	txm := &fakeTx{}
	pages := &fakeActivityPages{}
	uc := usecase.NewActivityCatalog(usecase.Deps{Tx: txm}, pages)

	page, err := uc.List(t.Context(), "user-a", "cultivo", "", 10)

	require.NoError(t, err)
	assert.Equal(t, []string{"ro"}, txm.modes)
	assert.Equal(t, "user-a", pages.sawUser, "the search must see the transaction context")
	assert.Equal(t, "999001", page.Items[0].Code)
}

func TestActivityCatalog_listKeepsTheInvalidCursorError(t *testing.T) {
	uc := usecase.NewActivityCatalog(usecase.Deps{Tx: &fakeTx{}}, &fakeActivityPages{err: usecase.ErrInvalidActivityCursor})

	_, err := uc.List(t.Context(), "user-a", "", "bad", 10)

	assert.ErrorIs(t, err, usecase.ErrInvalidActivityCursor)
}
