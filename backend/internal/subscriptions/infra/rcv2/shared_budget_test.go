package rcv2

import (
	"context"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

func TestSharedBudgetPoliciesUseD8Shares(t *testing.T) {
	policies := SharedBudgetPolicies()
	require.Equal(t, 432, policies["total"].Burst)
	require.Equal(t, 96, policies["sync"].Burst)
	require.Equal(t, 120, policies["sweep"].Burst)
	require.Equal(t, 216, policies["reserved"].Burst)
	for _, policy := range policies {
		require.NoError(t, policy.Validate())
	}
}

func TestSharedBudgetUsesPurposeShareAndHonorsClassAndGlobalDenial(t *testing.T) {
	total, syncBucket, sweep, reserved := &bucketStub{}, &bucketStub{}, &bucketStub{}, &bucketStub{}
	budget := newSharedBudget(total, syncBucket, sweep, reserved)
	for i, test := range []struct {
		purpose   Purpose
		want      *bucketStub
		wantCalls int
	}{
		{PurposeSync, syncBucket, 1}, {PurposeSweep, sweep, 1}, {PurposeWebhook, reserved, 1}, {PurposeReconcile, reserved, 2},
	} {
		allowed, _, err := budget.Take(context.Background(), test.purpose)
		require.NoError(t, err)
		require.True(t, allowed)
		require.Equal(t, i+1, total.calls)
		require.Equal(t, test.wantCalls, test.want.calls)
	}
	total.deny = true
	total.wait = time.Second
	allowed, wait, err := budget.Take(context.Background(), PurposeSync)
	require.NoError(t, err)
	require.False(t, allowed)
	require.Equal(t, time.Second, wait)
	require.Equal(t, 2, syncBucket.calls, "global denials may conservatively consume a class token")
	previousTotalCalls := total.calls
	previousReservedCalls := reserved.calls
	_, _, err = budget.Take(context.Background(), "unknown")
	require.ErrorIs(t, err, errUnknownPurpose)
	require.Equal(t, previousTotalCalls, total.calls, "unknown purpose must not spend a token")
	require.Equal(t, previousReservedCalls, reserved.calls)
	syncBucket.deny = true
	previousTotalCalls = total.calls
	allowed, _, err = budget.Take(context.Background(), PurposeSync)
	require.NoError(t, err)
	require.False(t, allowed)
	require.Equal(t, previousTotalCalls, total.calls, "a spent class share must protect other classes")
}

type bucketStub struct {
	calls int
	deny  bool
	wait  time.Duration
	err   error
}

func (b *bucketStub) Take(context.Context, string) (bool, time.Duration, error) {
	b.calls++
	if b.err != nil {
		return false, 0, b.err
	}
	return !b.deny, b.wait, nil
}
