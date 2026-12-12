package main

import (
	"fmt"
	"log/slog"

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
	logger *slog.Logger
}

type aiQuotaModule struct{ handler *aiQuotaHandler }

func newAIQuotaModule(w aiQuotaWiring) (aiQuotaModule, error) {
	if w.tx == nil || w.clock == nil || w.logger == nil {
		return aiQuotaModule{}, fmt.Errorf("%w: quota wiring", aiassistusecase.ErrMissingQuotaDependency)
	}
	for _, model := range []string{w.config.ExtractModel, w.config.EscalationModel} {
		if _, ok := w.config.Prices[model]; !ok {
			return aiQuotaModule{}, fmt.Errorf("AI model %q has no configured price in AI_PRICES", model)
		}
	}
	accessPolicy := access.NewPolicy(w.tx, accessgorm.NewStore(), accessgorm.NewStore(), w.clock)
	store := aiassiststore.New()
	consent, err := aiassistusecase.NewConsentService(w.tx, store, w.config.ConsentVersion)
	if err != nil {
		return aiQuotaModule{}, err
	}
	quota, err := aiassistusecase.NewQuotaService(w.tx, store, accessPolicy, consent, domain.QuotaPolicy{
		Location:       clock.Location(),
		TrialScanLimit: w.config.TrialScanLimit, TrialAdviceLimit: w.config.TrialAdviceLimit,
		PaidScanLimit: w.config.PaidScanLimit, PaidAdviceLimit: w.config.PaidAdviceLimit,
		TrialDailyCallLimit: w.config.TrialDailyCallLimit, PaidDailyCallLimit: w.config.PaidDailyCallLimit,
	}, w.clock, w.logger)
	if err != nil {
		return aiQuotaModule{}, err
	}
	return aiQuotaModule{handler: aiassisthttp.NewHandler(quota, consent)}, nil
}
