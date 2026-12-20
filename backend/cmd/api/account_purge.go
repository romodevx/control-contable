package main

import (
	"context"

	subscriptionscore "github.com/romodevx/control-contable/backend/cmd/internal/subscriptions"
	authdomain "github.com/romodevx/control-contable/backend/internal/auth/domain"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
	subscriptionsdomain "github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/infra/store"
)

// accountPurger is deleteMe's AccountDataPurger (M7-4.6): the subscriptions module's
// inbox purge and audit redaction, keyed by the same user hash its logs carry. It is
// wired whatever module_subscriptions says: the data exists whether or not the
// module is served.
type accountPurger struct {
	purge store.AccountPurge
}

// newAccountPurger keys the purge with the push token index pepper (the dev stack
// without one uses the fixed dev key, as the subscriptions core does).
func newAccountPurger(env config.Environment, pepper config.Secret) (accountPurger, error) {
	hasher, err := subscriptionscore.NewUserHasher(env, pepper)
	if err != nil {
		return accountPurger{}, err
	}
	purge, err := store.NewAccountPurge(hasher)
	if err != nil {
		return accountPurger{}, err
	}
	return accountPurger{purge: purge}, nil
}

// PurgeAccountData implements authusecase.AccountDataPurger.
func (p accountPurger) PurgeAccountData(ctx context.Context, id authdomain.UserID) error {
	return p.purge.PurgeUser(ctx, subscriptionsdomain.UserID(id.String()))
}
