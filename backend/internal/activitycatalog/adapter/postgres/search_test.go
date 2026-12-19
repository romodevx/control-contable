package postgres

import (
	"context"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"

	activitydomain "github.com/romodevx/control-contable/backend/internal/activitycatalog/domain"
)

func TestSearchPageValidatesBoundsAndOpaqueCursor(t *testing.T) {
	repo, err := NewRepository(100)
	require.NoError(t, err)
	_, err = repo.SearchPage(context.Background(), strings.Repeat("a", 81), "", 1)
	require.Error(t, err)
	_, err = repo.SearchPage(context.Background(), "query", "not-a-cursor", 1)
	require.ErrorIs(t, err, activitydomain.ErrInvalidCursor)
	_, err = repo.SearchPage(context.Background(), "query", "", 101)
	require.Error(t, err)
}

func TestSearchPageRejectsCursorFromDifferentQuery(t *testing.T) {
	repo, err := NewRepository(100)
	require.NoError(t, err)
	cursor, err := encodeCursor(pageCursor{Query: "first", Rank: 0.5, Code: "123"})
	require.NoError(t, err)
	_, err = repo.SearchPage(context.Background(), "second", cursor, 1)
	require.ErrorIs(t, err, activitydomain.ErrInvalidCursor)
}
