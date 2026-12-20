package main

import (
	"github.com/romodevx/control-contable/backend/adapter/http/flagshttp"
	"github.com/romodevx/control-contable/backend/adapter/http/health"
	aiassisthttp "github.com/romodevx/control-contable/backend/internal/aiassist/adapter/http"
	authhttp "github.com/romodevx/control-contable/backend/internal/auth/adapter/http"
	expenseshttp "github.com/romodevx/control-contable/backend/internal/expenses/adapter/http"
	incomeshttp "github.com/romodevx/control-contable/backend/internal/incomes/adapter/http"
	taxenginehttp "github.com/romodevx/control-contable/backend/internal/taxengine/adapter/http"
	taxpayershttp "github.com/romodevx/control-contable/backend/internal/taxpayers/adapter/http"
)

// api is the single gen.StrictServerInterface, built by embedding one handler
// per module (ADR-0001). Each module adds its handler struct here and deletes
// the stubs of the operations it builds from notbuilt.go.
type api struct {
	notBuilt //nolint:unused // empty while every operation is built; the next contract operation's stub goes on it (P0-29 FU2)
	*health.Handler
	*flagsHandler
	*authHandler
	*accountHandler
	*authhttp.SessionHandler
	*taxpayersHandler
	*incomesHandler
	*expensesHandler
	*taxEngineHandler
	*dashboardHandler
	*historyHandler
	*annualHandler
	*remindersHandler
	*aiQuotaHandler
	*aiExtractionHandler
	*aiAdviceHandler
	*aiActivitySuggestionHandler
	*webhookHandler
	*subscriptionStatusHandler
}

// flagsHandler and authHandler name the embedded handlers: health.Handler,
// flagshttp.Handler and authhttp.Handler would otherwise all be the embedded
// field "Handler". accountHandler is the auth module's account side (M1-09);
// taxpayersHandler serves module_taxpayers (M2-07), incomesHandler
// module_incomes (M3-06), expensesHandler module_expenses (M4-07),
// taxEngineHandler the built module_tax_engine operations (M5-21),
// dashboardHandler module_dashboard (M6-03, dashboard.go) and
// historyHandler module_history (M8-04, history.go), annualHandler
// module_annual (ANN-15, annual.go) and remindersHandler the built
// module_reminders operations (M9-04, reminders.go).
type (
	aiQuotaHandler              = aiassisthttp.Handler
	aiExtractionHandler         = aiassisthttp.ExtractionHandler
	aiAdviceHandler             = aiassisthttp.AdviceHandler
	aiActivitySuggestionHandler = aiassisthttp.ActivitySuggestionHandler
	flagsHandler                = flagshttp.Handler
	authHandler                 = authhttp.Handler
	accountHandler              = authhttp.AccountHandler
	taxpayersHandler            = taxpayershttp.Handler
	incomesHandler              = incomeshttp.Handler
	expensesHandler             = expenseshttp.Handler
	taxEngineHandler            = taxenginehttp.Handler
)
