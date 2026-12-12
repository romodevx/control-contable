package aiassisthttp_test

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	aiassisthttp "github.com/romodevx/control-contable/backend/internal/aiassist/adapter/http"
	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/access"
	"github.com/romodevx/control-contable/backend/internal/platform/principal"
)

func TestHandlerRequiresPrincipal(t *testing.T) {
	response, err := aiassisthttp.NewHandler(quotaReaderStub{}).GetAiQuota(context.Background(), gen.GetAiQuotaRequestObject{})
	require.NoError(t, err)
	unauthorized, ok := response.(gen.GetAiQuota401JSONResponse)
	require.True(t, ok)
	require.Equal(t, gen.ErrorCodeUnauthorized, unauthorized.Body.Error.Code)
}

func TestHandlerMapsQuota(t *testing.T) {
	reset := time.Date(2027, 1, 1, 6, 0, 0, 0, time.UTC)
	reader := quotaReaderStub{quota: usecase.Quota{
		Scans: usecaseState(2, 10), Advice: usecaseState(3, 10), AccessLevel: access.LevelPro,
		ResetsAt: &reset, UpgradeRequired: false,
	}}
	ctx := principal.With(context.Background(), principal.Principal{UserID: "user-1"})
	response, err := aiassisthttp.NewHandler(reader).GetAiQuota(ctx, gen.GetAiQuotaRequestObject{})
	require.NoError(t, err)
	mapped, ok := response.(gen.GetAiQuota200JSONResponse)
	require.True(t, ok)
	require.Equal(t, 2, mapped.Body.Scans.Used)
	require.Equal(t, 10, mapped.Body.Scans.Limit)
	require.Equal(t, 3, mapped.Body.Advice.Used)
	require.Equal(t, gen.Pro, mapped.Body.AccessLevel)
	require.Equal(t, &reset, mapped.Body.ResetsAt)
}

func TestHandlerPropagatesStateError(t *testing.T) {
	want := errors.New("state failed")
	ctx := principal.With(context.Background(), principal.Principal{UserID: "user-1"})
	_, err := aiassisthttp.NewHandler(quotaReaderStub{err: want}).GetAiQuota(ctx, gen.GetAiQuotaRequestObject{})
	require.ErrorIs(t, err, want)
}

type quotaReaderStub struct {
	quota usecase.Quota
	err   error
}

func (s quotaReaderStub) State(_ context.Context, userID string) (usecase.Quota, error) {
	if userID != "user-1" {
		return usecase.Quota{}, errors.New("unexpected user")
	}
	return s.quota, s.err
}

func usecaseState(used, limit int) domain.State {
	return domain.State{Used: used, Limit: limit}
}
