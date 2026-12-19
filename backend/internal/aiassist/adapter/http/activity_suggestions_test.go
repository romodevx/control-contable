package aiassisthttp_test

import (
	"context"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/adapter/http/gen"
	aiassisthttp "github.com/romodevx/control-contable/backend/internal/aiassist/adapter/http"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/principal"
)

type activitySuggestorFake struct {
	result  usecase.ActivitySuggestionResult
	err     error
	request usecase.ActivitySuggestionRequest
}

func (f *activitySuggestorFake) Suggest(_ context.Context, request usecase.ActivitySuggestionRequest) (usecase.ActivitySuggestionResult, error) {
	f.request = request
	return f.result, f.err
}

func TestActivitySuggestionHandlerMapsSanitizedSuggestionAndRequestIdentity(t *testing.T) {
	suggestor := &activitySuggestorFake{result: usecase.ActivitySuggestionResult{Suggestions: []usecase.ActivitySuggestion{{Code: "621", SATDescription: "SAT value", Label: "Diseño web", Confidence: .91}}}}
	handler := aiassisthttp.NewActivitySuggestionHandler(suggestor, clock.NewSystem())
	ctx := principal.With(context.Background(), principal.Principal{UserID: "user-1"})
	response, err := handler.SuggestEconomicActivities(ctx, gen.SuggestEconomicActivitiesRequestObject{
		Params: gen.SuggestEconomicActivitiesParams{IdempotencyKey: "key-1"},
		Body:   &gen.EconomicActivitySuggestionRequest{Description: "Diseño de páginas web"},
	})
	require.NoError(t, err)
	got, ok := response.(gen.SuggestEconomicActivities200JSONResponse)
	require.True(t, ok)
	require.Equal(t, "user-1", suggestor.request.UserID)
	require.Equal(t, "key-1", suggestor.request.IdempotencyKey)
	require.Equal(t, "621", got.Body.Suggestions[0].Code)
	require.Equal(t, "SAT value", got.Body.Suggestions[0].SatDescription)
	require.Equal(t, "Diseño web", got.Body.Suggestions[0].Label)
}

func TestActivitySuggestionHandlerMapsQuotaAndProviderErrors(t *testing.T) {
	for _, tc := range []struct {
		name string
		err  error
		want any
	}{
		{name: "quota exhausted", err: usecase.ErrQuotaExhausted, want: gen.ErrorCodeQuotaExhausted},
		{name: "provider unavailable", err: usecase.ErrGlobalCostCapReached, want: gen.ErrorCodeUpstreamUnavailable},
	} {
		t.Run(tc.name, func(t *testing.T) {
			handler := aiassisthttp.NewActivitySuggestionHandler(&activitySuggestorFake{err: tc.err}, clock.NewFixed(time.Now()))
			ctx := principal.With(context.Background(), principal.Principal{UserID: "user-1"})
			response, err := handler.SuggestEconomicActivities(ctx, gen.SuggestEconomicActivitiesRequestObject{
				Params: gen.SuggestEconomicActivitiesParams{IdempotencyKey: "key-1"},
				Body:   &gen.EconomicActivitySuggestionRequest{Description: "Diseño de páginas web"},
			})
			require.NoError(t, err)
			got, ok := response.(gen.SuggestEconomicActivities429JSONResponse)
			if tc.want == gen.ErrorCodeUpstreamUnavailable {
				got503, ok503 := response.(gen.SuggestEconomicActivities503JSONResponse)
				require.True(t, ok503)
				require.Equal(t, tc.want, got503.Body.Error.Code)
				return
			}
			require.True(t, ok)
			require.Equal(t, tc.want, got.Body.Error.Code)
		})
	}
}

func TestActivitySuggestionHandlerMapsRateLimitWithRetryAfter(t *testing.T) {
	handler := aiassisthttp.NewActivitySuggestionHandler(&activitySuggestorFake{err: &usecase.ErrRateLimited{RetryAfter: 1500 * time.Millisecond}}, clock.NewSystem())
	ctx := principal.With(context.Background(), principal.Principal{UserID: "user-1"})
	response, err := handler.SuggestEconomicActivities(ctx, gen.SuggestEconomicActivitiesRequestObject{
		Params: gen.SuggestEconomicActivitiesParams{IdempotencyKey: "key-1"},
		Body:   &gen.EconomicActivitySuggestionRequest{Description: "Diseño de páginas web"},
	})
	require.NoError(t, err)
	got, ok := response.(gen.SuggestEconomicActivities429JSONResponse)
	require.True(t, ok)
	require.Equal(t, gen.ErrorCodeRateLimited, got.Body.Error.Code)
	require.Equal(t, 2, got.Headers.RetryAfter)
}

func TestActivitySuggestionHandlerMapsInvalidDescriptionToValidationError(t *testing.T) {
	handler := aiassisthttp.NewActivitySuggestionHandler(&activitySuggestorFake{err: usecase.ErrInvalidActivitySuggestionInput}, clock.NewSystem())
	ctx := principal.With(context.Background(), principal.Principal{UserID: "user-1"})
	response, err := handler.SuggestEconomicActivities(ctx, gen.SuggestEconomicActivitiesRequestObject{
		Body:   &gen.EconomicActivitySuggestionRequest{Description: "ab"},
		Params: gen.SuggestEconomicActivitiesParams{IdempotencyKey: "key"},
	})
	require.NoError(t, err)
	badRequest, ok := response.(gen.SuggestEconomicActivities400JSONResponse)
	require.True(t, ok)
	require.Equal(t, gen.ErrorCodeValidationFailed, badRequest.Body.Error.Code)
	require.NotNil(t, badRequest.Body.Error.Details)
	require.Equal(t, "description", (*badRequest.Body.Error.Details)[0].Field)
}
