package main

import (
	"fmt"

	aiassisthttp "github.com/romodevx/control-contable/backend/internal/aiassist/adapter/http"
	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	aiassiststore "github.com/romodevx/control-contable/backend/internal/aiassist/infra/store"
	aiassistusecase "github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/platform/access"
	"github.com/romodevx/control-contable/backend/internal/platform/access/accessgorm"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
	"github.com/romodevx/control-contable/backend/internal/platform/tx"
)

// aiQuotaWiring is the quota module's composition root input.
type aiQuotaWiring struct {
	config config.AI
	tx     tx.Manager
	clock  clock.Clock
}

type aiQuotaModule struct{ handler *aiQuotaHandler }

func newAIQuotaModule(w aiQuotaWiring) (aiQuotaModule, error) {
	if w.tx == nil || w.clock == nil {
		return aiQuotaModule{}, fmt.Errorf("%w: quota wiring", aiassistusecase.ErrMissingQuotaDependency)
	}
	accessPolicy := access.NewPolicy(w.tx, accessgorm.NewStore(), accessgorm.NewStore(), w.clock)
	quota, err := aiassistusecase.NewQuotaService(w.tx, aiassiststore.New(), accessPolicy, domain.QuotaPolicy{
		TrialScanLimit: w.config.TrialScanLimit, TrialAdviceLimit: w.config.TrialAdviceLimit,
		PaidScanLimit: w.config.PaidScanLimit, PaidAdviceLimit: w.config.PaidAdviceLimit,
	}, w.clock)
	if err != nil {
		return aiQuotaModule{}, err
	}
	return aiQuotaModule{handler: aiassisthttp.NewHandler(quota)}, nil
}
