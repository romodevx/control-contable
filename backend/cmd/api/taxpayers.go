package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"

	"github.com/romodevx/control-contable/backend/adapter/http/router"
	"github.com/romodevx/control-contable/backend/cmd/internal/sealing"
	activitypostgres "github.com/romodevx/control-contable/backend/internal/activitycatalog/adapter/postgres"
	activitydomain "github.com/romodevx/control-contable/backend/internal/activitycatalog/domain"
	expinfra "github.com/romodevx/control-contable/backend/internal/expenses/infra"
	incomesinfra "github.com/romodevx/control-contable/backend/internal/incomes/infra"
	"github.com/romodevx/control-contable/backend/internal/platform/access"
	"github.com/romodevx/control-contable/backend/internal/platform/access/accessgorm"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
	"github.com/romodevx/control-contable/backend/internal/platform/crypto"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/platform/ratelimit"
	"github.com/romodevx/control-contable/backend/internal/platform/ratelimit/ratelimitpg"
	"github.com/romodevx/control-contable/backend/internal/platform/tx"
	taxpayershttp "github.com/romodevx/control-contable/backend/internal/taxpayers/adapter/http"
	"github.com/romodevx/control-contable/backend/internal/taxpayers/infra"
	"github.com/romodevx/control-contable/backend/internal/taxpayers/usecase"
)

const maxActivityPageSize = 100

// taxpayersWiring is what the taxpayers module needs from the composition
// root.
type taxpayersWiring struct {
	env    config.Environment
	keys   config.Taxpayers
	flags  router.FlagGate
	tx     *pgdb.TxManager // the shared cc_app unit of work (appTx)
	limits *ratelimitpg.Store
	clock  clock.Clock // nil is the system clock
	logger *slog.Logger
}

// taxpayersModule is the taxpayers module's HTTP side: the handler of its
// operations and its per-user write budget (S-10) for the router.
type taxpayersModule struct {
	handler    *taxpayershttp.Handler
	userLimits map[string]router.Limiter
	// tx is the cc_app unit of work the record modules share: CheckRegime
	// joins their transaction only through the same manager.
	tx tx.Manager
	// queries is the read side M3/M4 consume (TaxpayerRegimeChecker,
	// TaxpayerProfileReader).
	queries *usecase.Queries
}

// newTaxpayersModule wires the taxpayers use cases (M2-05, M2-06) over the
// cc_app unit of work, the RFC vault and the access policy.
func newTaxpayersModule(w taxpayersWiring) (taxpayersModule, error) {
	deps, err := newTaxpayersDeps(w)
	if err != nil {
		return taxpayersModule{}, err
	}
	activitySearch, err := activitypostgres.NewRepository(maxActivityPageSize)
	if err != nil {
		return taxpayersModule{}, err
	}
	handler := taxpayershttp.NewHandler(taxpayershttp.UseCases{
		Taxpayers: usecase.NewTaxpayers(deps), Regimes: usecase.NewRegimes(deps), Catalog: usecase.NewCatalog(deps), Activities: usecase.NewActivityCatalog(deps, activityPageAdapter{search: activitySearch}),
	})
	handler.SetActivityFlag(w.flags)
	return taxpayersModule{
		handler:    handler,
		userLimits: bucketsOf(w.limits, taxpayershttp.UserLimits),
		tx:         deps.Tx,
		queries:    usecase.NewQueries(deps),
	}, nil
}

type activityPageAdapter struct {
	search activitydomain.PaginatedActivitySearch
}

func (a activityPageAdapter) SearchPage(ctx context.Context, query, cursor string, limit int) (usecase.EconomicActivityCatalogPage, error) {
	page, err := a.search.SearchPage(ctx, query, cursor, limit)
	if errors.Is(err, activitydomain.ErrInvalidCursor) {
		return usecase.EconomicActivityCatalogPage{}, usecase.ErrInvalidActivityCursor
	}
	if err != nil {
		return usecase.EconomicActivityCatalogPage{}, err
	}
	out := usecase.EconomicActivityCatalogPage{NextCursor: page.NextCursor, Items: make([]usecase.EconomicActivityCatalogItem, 0, len(page.Items))}
	for _, item := range page.Items {
		out.Items = append(out.Items, usecase.EconomicActivityCatalogItem{Code: item.Code, Description: item.Description, Group: item.Group, Subgroup: item.Subgroup})
	}
	return out, nil
}

// newTaxpayersDeps builds the taxpayers ports over the shared cc_app unit
// of work.
func newTaxpayersDeps(w taxpayersWiring) (usecase.Deps, error) {
	if w.tx == nil {
		return usecase.Deps{}, fmt.Errorf("taxpayers: %w", errNoAppTx)
	}
	txm := w.tx
	vault, err := newRFCVault(w)
	if err != nil {
		return usecase.Deps{}, err
	}
	store, catalog := infra.NewStore(), infra.NewCatalog()
	return usecase.Deps{
		Tx: txm,
		// Access stays on the system clock: trial windows are measured against the
		// database's created_at, so a pinned test day would end every trial.
		Access:    access.NewPolicy(txm, accessgorm.NewStore(), accessgorm.NewStore(), clock.NewSystem()),
		Taxpayers: store, Activities: store, Regimes: store, Catalog: catalog, Directory: catalog,
		Records: regimeRecords{expenses: expinfra.NewStore(), incomes: incomesinfra.NewStore()},
		RFC:     vault, Clock: orSystem(w.clock), Logger: w.logger,
	}, nil
}

// bucketsOf builds the router's per-user limits from a module adapter's
// policies by operationId: the writes of one scope share one bucket per
// user.
func bucketsOf(limits *ratelimitpg.Store, policies map[string]ratelimit.Policy) map[string]router.Limiter {
	out := make(map[string]router.Limiter, len(policies))
	for op, policy := range policies {
		out[op] = limits.Bucket(policy)
	}
	return out
}

// newRFCVault builds the RFC vault (S-1, S-2) from the configured keys. In
// dev a missing key becomes an ephemeral random one, logged as such: RFCs
// sealed with it cannot be opened, nor matched as duplicates, after a
// restart. Outside dev config requires both keys.
func newRFCVault(w taxpayersWiring) (*infra.RFCVault, error) {
	key, err := keyOrEphemeral(w.env, w.logger, w.keys.RFCKey, "RFC_ENC_KEY", crypto.KeySize)
	if err != nil {
		return nil, err
	}
	pepper, err := keyOrEphemeral(w.env, w.logger, w.keys.RFCIndexPepper, "RFC_INDEX_PEPPER", crypto.MinPepperSize)
	if err != nil {
		return nil, err
	}
	keyring, err := sealing.Keyring(w.keys.RFCKeyID, key, w.keys.RFCPrevious)
	if err != nil {
		return nil, fmt.Errorf("taxpayers: rfc keyring: %w", err)
	}
	index, err := crypto.NewRFCIndex(pepper)
	if err != nil {
		return nil, fmt.Errorf("taxpayers: rfc index: %w", err)
	}
	return infra.NewRFCVault(keyring, index), nil
}
