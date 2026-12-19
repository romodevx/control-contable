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
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/principal"
)

func TestHandlerRequiresPrincipal(t *testing.T) {
	response, err := aiassisthttp.NewHandler(quotaReaderStub{}, nil).GetAiQuota(context.Background(), gen.GetAiQuotaRequestObject{})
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
		ConsentVersion: "2026-12-v2", ConsentAccepted: true,
	}}
	ctx := principal.With(context.Background(), principal.Principal{UserID: "user-1"})
	response, err := aiassisthttp.NewHandler(reader, nil).GetAiQuota(ctx, gen.GetAiQuotaRequestObject{})
	require.NoError(t, err)
	mapped, ok := response.(gen.GetAiQuota200JSONResponse)
	require.True(t, ok)
	require.Equal(t, 2, mapped.Body.Scans.Used)
	require.Equal(t, 10, mapped.Body.Scans.Limit)
	require.Equal(t, 3, mapped.Body.Advice.Used)
	require.Equal(t, gen.Pro, mapped.Body.AccessLevel)
	require.Equal(t, &reset, mapped.Body.ResetsAt)
	require.Equal(t, gen.AiConsentState{CurrentVersion: "2026-12-v2", Accepted: true}, mapped.Body.Consent)
}

func TestHandlerAcceptsConsentForAuthenticatedUser(t *testing.T) {
	consent := &consentAcceptorStub{}
	ctx := principal.With(context.Background(), principal.Principal{UserID: "user-1"})
	response, err := aiassisthttp.NewHandler(quotaReaderStub{}, consent).AcceptAiConsent(ctx,
		gen.AcceptAiConsentRequestObject{Body: &gen.AiConsentRequest{Version: "2026-12-v2"}})
	require.NoError(t, err)
	require.IsType(t, gen.AcceptAiConsent204Response{}, response)
	require.Equal(t, "user-1", consent.userID)
	require.Equal(t, "2026-12-v2", consent.version)
}

func TestHandlerWithdrawsConsentForAuthenticatedUser(t *testing.T) {
	consent := &consentAcceptorStub{}
	ctx := principal.With(context.Background(), principal.Principal{UserID: "user-1"})
	response, err := aiassisthttp.NewHandler(quotaReaderStub{}, consent).WithdrawAiConsent(ctx,
		gen.WithdrawAiConsentRequestObject{})
	require.NoError(t, err)
	withdrawn, ok := response.(gen.WithdrawAiConsent204Response)
	require.True(t, ok)
	require.NotNil(t, withdrawn.Headers.CacheControl)
	require.Equal(t, "no-store", *withdrawn.Headers.CacheControl)
	require.Equal(t, "user-1", consent.withdrawnUserID)
}

func TestHandlerRequiresPrincipalToWithdrawConsent(t *testing.T) {
	response, err := aiassisthttp.NewHandler(quotaReaderStub{}, &consentAcceptorStub{}).WithdrawAiConsent(context.Background(),
		gen.WithdrawAiConsentRequestObject{})
	require.NoError(t, err)
	unauthorized, ok := response.(gen.WithdrawAiConsent401JSONResponse)
	require.True(t, ok)
	require.Equal(t, gen.ErrorCodeUnauthorized, unauthorized.Body.Error.Code)
}

func TestHandlerRejectsMissingConsentBody(t *testing.T) {
	ctx := principal.With(context.Background(), principal.Principal{UserID: "user-1"})
	_, err := aiassisthttp.NewHandler(quotaReaderStub{}, &consentAcceptorStub{}).AcceptAiConsent(ctx,
		gen.AcceptAiConsentRequestObject{})
	var appError *apperr.Error
	require.ErrorAs(t, err, &appError)
	require.Equal(t, apperr.CodeValidationFailed, appError.Code)
	require.Equal(t, []apperr.FieldError{{Field: "version", Code: "required", Message: "This field is required."}}, appError.Fields)
}

func TestHandlerPropagatesStateError(t *testing.T) {
	want := errors.New("state failed")
	ctx := principal.With(context.Background(), principal.Principal{UserID: "user-1"})
	_, err := aiassisthttp.NewHandler(quotaReaderStub{err: want}, nil).GetAiQuota(ctx, gen.GetAiQuotaRequestObject{})
	require.ErrorIs(t, err, want)
}

type quotaReaderStub struct {
	quota usecase.Quota
	err   error
}

type consentAcceptorStub struct {
	userID          string
	version         string
	withdrawnUserID string
}

func (s *consentAcceptorStub) Accept(_ context.Context, userID, version string) error {
	s.userID, s.version = userID, version
	return nil
}

func (s *consentAcceptorStub) Withdraw(_ context.Context, userID string) error {
	s.withdrawnUserID = userID
	return nil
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
