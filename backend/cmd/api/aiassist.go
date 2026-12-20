package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"time"

	"github.com/romodevx/control-contable/backend/adapter/http/router"
	activitypostgres "github.com/romodevx/control-contable/backend/internal/activitycatalog/adapter/postgres"
	activitydomain "github.com/romodevx/control-contable/backend/internal/activitycatalog/domain"
	aiassisthttp "github.com/romodevx/control-contable/backend/internal/aiassist/adapter/http"
	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/infra/anthropicai"
	"github.com/romodevx/control-contable/backend/internal/aiassist/infra/cfdixml"
	"github.com/romodevx/control-contable/backend/internal/aiassist/infra/fakeai"
	aiassiststore "github.com/romodevx/control-contable/backend/internal/aiassist/infra/store"
	"github.com/romodevx/control-contable/backend/internal/aiassist/infra/upload"
	aiassistusecase "github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	expensesdomain "github.com/romodevx/control-contable/backend/internal/expenses/domain"
	expensesusecase "github.com/romodevx/control-contable/backend/internal/expenses/usecase"
	"github.com/romodevx/control-contable/backend/internal/kernel/fiscal"
	legaldomain "github.com/romodevx/control-contable/backend/internal/legalcorpus/domain"
	legalpostgres "github.com/romodevx/control-contable/backend/internal/legalcorpus/infra/postgres"
	"github.com/romodevx/control-contable/backend/internal/platform/access"
	"github.com/romodevx/control-contable/backend/internal/platform/access/accessgorm"
	"github.com/romodevx/control-contable/backend/internal/platform/apperr"
	"github.com/romodevx/control-contable/backend/internal/platform/clock"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
	"github.com/romodevx/control-contable/backend/internal/platform/pgdb"
	"github.com/romodevx/control-contable/backend/internal/platform/ratelimit"
	"github.com/romodevx/control-contable/backend/internal/platform/ratelimit/ratelimitpg"
	"github.com/romodevx/control-contable/backend/internal/platform/tx"
	taxpayerdomain "github.com/romodevx/control-contable/backend/internal/taxpayers/domain"
	taxpayersusecase "github.com/romodevx/control-contable/backend/internal/taxpayers/usecase"
)

// aiQuotaWiring is the quota module's composition root input.
type aiQuotaWiring struct {
	env        config.Environment
	config     config.AI
	tx         tx.Manager
	clock      clock.Clock
	logger     *slog.Logger
	limits     *ratelimitpg.Store
	taxpayers  aiTaxpayerQueries
	categories expensesusecase.CategoryCodeReader
	reader     aiassistusecase.DocumentReader
	rules      aiassistusecase.AdviceRules
	flags      router.FlagGate
}

type aiQuotaModule struct {
	handler                   *aiQuotaHandler
	extractionHandler         *aiassisthttp.ExtractionHandler
	adviceHandler             *aiassisthttp.AdviceHandler
	activitySuggestionHandler *aiassisthttp.ActivitySuggestionHandler
	userLimits                map[string]router.Limiter
	operationLimits           map[string]router.Limiter
}

// 100,000 tokens conservatively covers document vision/PDF input and advice context.
// Output uses anthropicai.MaxOutputTokens; extraction also reserves the escalation attempt.
const aiInputReservationTokens int64 = 100_000

func aiassistCostReservation(extractModel, escalationModel string, prices domain.PriceTable) int64 {
	return domain.CostReservationMicroUSD(extractModel, prices, aiInputReservationTokens, anthropicai.MaxOutputTokens) +
		domain.CostReservationMicroUSD(escalationModel, prices, aiInputReservationTokens, anthropicai.MaxOutputTokens)
}

// requireHaikuForRealProvider enforces the owner's Haiku-only rule for grounded
// advice (MODULE-aiassist 2.4a) when the real Anthropic provider is configured:
// AI_PROVIDER=anthropic and an API key. A fake or keyless setup never calls a
// model, so the check is skipped and does not block the boot. The adapter
// (anthropicai grounded advice) still fails closed per call.
func requireHaikuForRealProvider(cfg config.AI) error {
	if cfg.Provider != "anthropic" || cfg.APIKey.IsZero() {
		return nil
	}
	if !strings.Contains(strings.ToLower(cfg.ExtractModel), "haiku") {
		return errors.New("AI_EXTRACT_MODEL must be a Haiku model for grounded deductibility advice")
	}
	return nil
}

func newAIQuotaModule(w aiQuotaWiring) (aiQuotaModule, error) {
	if w.tx == nil || w.clock == nil || w.logger == nil {
		return aiQuotaModule{}, fmt.Errorf("%w: quota wiring", aiassistusecase.ErrMissingQuotaDependency)
	}
	for _, model := range []string{w.config.ExtractModel, w.config.EscalationModel} {
		if _, ok := w.config.Prices[model]; !ok {
			return aiQuotaModule{}, fmt.Errorf("AI model %q has no configured price in AI_PRICES", model)
		}
	}
	if err := requireHaikuForRealProvider(w.config); err != nil {
		return aiQuotaModule{}, err
	}
	scanReservation := aiassistCostReservation(w.config.ExtractModel, w.config.EscalationModel, aiPrices(w.config.Prices))
	if w.config.UserDailyCostCapMicroUSD < scanReservation {
		return aiQuotaModule{}, fmt.Errorf("AI_USER_DAILY_COST_CAP_MICRO_USD (%d) must be at least the scan reservation (%d micro-USD)", w.config.UserDailyCostCapMicroUSD, scanReservation)
	}
	if w.config.GlobalDailyCostCapMicroUSD < w.config.UserDailyCostCapMicroUSD {
		return aiQuotaModule{}, fmt.Errorf("AI_GLOBAL_DAILY_COST_CAP_MICRO_USD (%d) must be at least AI_USER_DAILY_COST_CAP_MICRO_USD (%d)", w.config.GlobalDailyCostCapMicroUSD, w.config.UserDailyCostCapMicroUSD)
	}
	perMinute := ratelimit.PerWindow("user_ai_document_extraction", w.config.PerMinuteCallLimit, time.Minute)
	if err := perMinute.Validate(); err != nil {
		return aiQuotaModule{}, fmt.Errorf("AI_PER_MINUTE_CALL_LIMIT: %w", err)
	}
	activityPerMinute := ratelimit.PerWindow("ip_activity_suggestions", w.config.PerMinuteCallLimit, time.Minute)
	if err := activityPerMinute.Validate(); err != nil {
		return aiQuotaModule{}, fmt.Errorf("AI_PER_MINUTE_CALL_LIMIT: %w", err)
	}
	if w.limits == nil || w.taxpayers == nil || w.categories == nil || w.rules == nil {
		return aiQuotaModule{}, fmt.Errorf("%w: extraction wiring", aiassistusecase.ErrMissingExtractionDependency)
	}
	accessPolicy := access.NewPolicy(w.tx, accessgorm.NewStore(), accessgorm.NewStore(), w.clock)
	store := aiassiststore.New()
	consent, err := aiassistusecase.NewConsentService(w.tx, store, w.config.ConsentVersion, w.clock)
	if err != nil {
		return aiQuotaModule{}, err
	}
	quota, err := aiassistusecase.NewQuotaService(w.tx, store, accessPolicy, consent, domain.QuotaPolicy{
		Location:       clock.Location(),
		TrialScanLimit: w.config.TrialScanLimit, TrialAdviceLimit: w.config.TrialAdviceLimit,
		PaidScanLimit: w.config.PaidScanLimit, PaidAdviceLimit: w.config.PaidAdviceLimit,
		TrialDailyCallLimit: w.config.TrialDailyCallLimit, PaidDailyCallLimit: w.config.PaidDailyCallLimit,
		UserDailyCostCapMicroUSD: w.config.UserDailyCostCapMicroUSD, GlobalDailyCostCapMicroUSD: w.config.GlobalDailyCostCapMicroUSD,
		ScanReservationMicroUSD:   scanReservation,
		AdviceReservationMicroUSD: domain.CostReservationMicroUSD(w.config.ExtractModel, aiPrices(w.config.Prices), aiInputReservationTokens, anthropicai.MaxOutputTokens),
	}, w.clock, w.logger)
	if err != nil {
		return aiQuotaModule{}, err
	}
	reader := w.reader
	if reader == nil {
		if w.config.Provider == "fake" {
			reader = fakeai.New()
		} else {
			reader = anthropicai.New(w.config)
		}
	}
	if w.reader == nil && w.config.Provider != "fake" && w.config.APIKey.Reveal() == "" {
		intended := w.config.Required || (w.flags != nil && w.flags.Enabled(context.Background(), aiassistModuleFlag))
		w.logger.Log(context.Background(), aiKeyMissingLogLevel(w.env, intended), "AI module unavailable: ANTHROPIC_API_KEY is not configured",
			slog.String("event", "ai_provider_key_missing"), slog.String("severity", aiKeyMissingSeverity(w.env, intended)),
			slog.Bool("ai_intended", intended))
		reader = unavailableDocumentReader{}
	}
	breaker, err := aiassistusecase.NewCircuitBreaker(w.config.CircuitFailureThreshold, w.config.CircuitCooldown, w.clock, w.logger)
	if err != nil {
		return aiQuotaModule{}, err
	}
	inFlight := aiassistusecase.NewInFlightLimiter(w.config.MaxInflightPerUser)
	extractor, err := aiassistusecase.NewExtractor(aiassistusecase.ExtractorDependencies{
		Tx: w.tx, Inspector: upload.Inspector{Decodes: upload.NewDecodeSemaphore(w.config.MaxConcurrentDecodes)}, XML: cfdixml.Parser{}, Consent: consent,
		Idempotency: store, Limiter: inFlight,
		Quota: quota, Reader: aiassistusecase.CircuitDocumentReader{Provider: reader, Breaker: breaker}, Catalog: categoryCodeAdapter{reader: w.categories},
		RFCs: taxpayerRFCAdapter{queries: w.taxpayers}, ExtractModel: w.config.ExtractModel,
		EscalationModel: w.config.EscalationModel, ProviderTimeout: w.config.RequestTimeout, Prices: aiPrices(w.config.Prices), Clock: w.clock, Logger: w.logger,
	})
	if err != nil {
		return aiQuotaModule{}, err
	}
	classifier, ok := reader.(aiassistusecase.CategoryClassifier)
	if !ok {
		classifier = unavailableCategoryClassifier{}
	}
	classifier = aiassistusecase.CircuitCategoryClassifier{Provider: classifier, Breaker: breaker}
	groundedClassifier, ok := reader.(aiassistusecase.GroundedClassifier)
	if !ok {
		groundedClassifier = unavailableGroundedClassifier{}
	}
	passages, err := legalpostgres.NewRepository(legaldomain.MaxSearchResults)
	if err != nil {
		return aiQuotaModule{}, err
	}
	advisor, err := aiassistusecase.NewAdvisor(aiassistusecase.AdvisorDependencies{
		Tx: w.tx, Rules: w.rules, Consent: consent, Idempotency: store, Limiter: inFlight,
		Quota: quota, Classifier: classifier, GroundedClassifier: aiassistusecase.CircuitGroundedClassifier{Provider: groundedClassifier, Breaker: breaker}, GroundingFlag: w.flags,
		Activity: taxpayerAdviceActivity{}, RuleRefs: adviceRuleRefs{repo: legalpostgres.NewRuleRefsRepository()}, Passages: advicePassages{repo: passages}, Model: w.config.ExtractModel,
		Prices: aiPrices(w.config.Prices), Clock: w.clock, Logger: w.logger,
	})
	if err != nil {
		return aiQuotaModule{}, err
	}
	activityClassifier, ok := reader.(aiassistusecase.ActivityClassifier)
	if !ok {
		activityClassifier = unavailableActivityClassifier{}
	}
	activitySearch, err := activitypostgres.NewRepository(activitydomain.MaxSearchResults)
	if err != nil {
		return aiQuotaModule{}, err
	}
	activitySuggester, err := aiassistusecase.NewActivitySuggester(aiassistusecase.ActivitySuggestionDependencies{
		Tx: w.tx, Consent: consent, Idempotency: store, Limiter: inFlight, Quota: quota,
		Search: activityCatalogAdapter{search: activitySearch}, Sanitizer: taxpayerActivityLabelSanitizer{},
		Classifier: aiassistusecase.CircuitActivityClassifier{Provider: activityClassifier, Breaker: breaker},
		Model:      w.config.ExtractModel, Prices: aiPrices(w.config.Prices), Clock: w.clock, Logger: w.logger, Timeout: w.config.RequestTimeout,
	})
	if err != nil {
		return aiQuotaModule{}, err
	}
	return aiQuotaModule{
		handler: aiassisthttp.NewHandler(quota, consent),
		extractionHandler: aiassisthttp.NewExtractionHandler(aiassisthttp.ExtractionDependencies{
			Extractor: extractor, Taxpayers: dashboardTaxpayers{reader: w.taxpayers}, Clock: w.clock,
		}),
		adviceHandler:             aiassisthttp.NewAdviceHandler(advisor, dashboardTaxpayers{reader: w.taxpayers}, w.clock),
		activitySuggestionHandler: aiassisthttp.NewActivitySuggestionHandler(activitySuggester, w.clock),
		userLimits: map[string]router.Limiter{
			"createDocumentExtraction":  w.limits.Bucket(perMinute),
			"getDeductibilityAdvice":    w.limits.Bucket(perMinute),
			"suggestEconomicActivities": w.limits.Bucket(perMinute),
		},
		operationLimits: map[string]router.Limiter{
			"suggestEconomicActivities": w.limits.Bucket(activityPerMinute),
		},
	}, nil
}

type adviceRuleRefs struct {
	repo legalpostgres.RuleRefsRepository
}

func (a adviceRuleRefs) Refs(ctx context.Context, category, regime string, year int) ([]string, error) {
	return a.repo.Refs(ctx, category, regime, year)
}

type advicePassages struct{ repo legalpostgres.Repository }

func (a advicePassages) Search(ctx context.Context, query string, year, limit int) ([]aiassistusecase.LegalPassage, error) {
	found, err := a.repo.Search(ctx, query, legaldomain.SearchFilter{FiscalYear: year}, limit)
	if err != nil {
		return nil, err
	}
	out := make([]aiassistusecase.LegalPassage, 0, len(found))
	for _, passage := range found {
		mapped, err := adviceLegalPassage(passage)
		if err != nil {
			return nil, err
		}
		out = append(out, mapped)
	}
	return out, nil
}

func (a advicePassages) LookupByKey(ctx context.Context, year int, key string) (aiassistusecase.LegalPassage, bool, error) {
	passage, found, err := a.repo.LookupByKey(ctx, year, key)
	if err != nil || !found {
		return aiassistusecase.LegalPassage{}, found, err
	}
	mapped, err := adviceLegalPassage(passage)
	return mapped, found, err
}

func (a advicePassages) ActiveVersion(ctx context.Context, year int) (string, bool, error) {
	return a.repo.ActiveVersion(ctx, year)
}

func adviceLegalPassage(passage legaldomain.Passage) (aiassistusecase.LegalPassage, error) {
	publishedOn, err := time.Parse(time.DateOnly, passage.PublishedOn)
	if err != nil {
		return aiassistusecase.LegalPassage{}, fmt.Errorf("parse legal passage published date: %w", err)
	}
	return aiassistusecase.LegalPassage{ID: passage.PassageKey, Text: passage.Text, ContentHash: passage.ContentHash,
		Document: passage.DocumentCode, Reference: passage.Reference, OfficialURL: passage.OfficialURL,
		Version: passage.Version, PublishedOn: publishedOn}, nil
}

type taxpayerAdviceActivity struct{}

func (taxpayerAdviceActivity) Activity(ctx context.Context, userID, taxpayerID string) (string, string, bool, error) {
	db, err := pgdb.Conn(ctx)
	if err != nil {
		return "", "", false, err
	}
	var row struct {
		Label *string `gorm:"column:economic_activity_label"`
		Code  *string `gorm:"column:economic_activity_code"`
	}
	if err := db.Raw(`SELECT economic_activity_label, economic_activity_code FROM taxpayers WHERE id=? AND user_id=?`, taxpayerID, userID).Scan(&row).Error; err != nil {
		return "", "", false, fmt.Errorf("read taxpayer activity: %w", err)
	}
	if row.Label == nil || row.Code == nil {
		return "", "", false, nil
	}
	return *row.Label, *row.Code, true, nil
}

// aiassistModuleFlag is the module whose startup state says the environment intends AI.
const aiassistModuleFlag = "module_aiassist"

// aiKeyMissingLogLevel: a missing key only matters where AI is intended (module_aiassist
// ON at startup, or AI_PROVIDER_REQUIRED=true): ERROR in shared environments so alerting
// fires, WARN locally. Where AI is not intended (ai_enabled = false) it is INFO, not noise.
// The flag can still flip at runtime; AI_PROVIDER_REQUIRED covers a planned enablement.
func aiKeyMissingLogLevel(env config.Environment, intended bool) slog.Level {
	switch {
	case !intended:
		return slog.LevelInfo
	case env == config.EnvStaging || env == config.EnvProduction:
		return slog.LevelError
	default:
		return slog.LevelWarn
	}
}

func aiKeyMissingSeverity(env config.Environment, intended bool) string {
	return aiKeyMissingLogLevel(env, intended).String()
}

type adviceRulesAdapter struct{ expenses *expensesusecase.Expenses }

func (a adviceRulesAdapter) Context(ctx context.Context, userID, taxpayerID string, regime fiscal.RegimeCode, paidOn fiscal.Date) ([]string, error) {
	codes, err := a.expenses.AdviceCategories(ctx, expensesusecase.AdviceContextInput{UserID: userID, TaxpayerID: taxpayerID, Regime: regime, PaidOn: paidOn})
	if err != nil {
		return nil, err
	}
	result := make([]string, len(codes))
	for i, code := range codes {
		result[i] = string(code)
	}
	return result, nil
}

func (a adviceRulesAdapter) Facts(ctx context.Context, input aiassistusecase.AdviceFactsInput) (domain.AdviceFacts, error) {
	facts, err := a.expenses.AdviceFacts(ctx, expensesusecase.AdviceFactsInput{
		UserID: input.UserID, TaxpayerID: input.TaxpayerID, Regime: input.Regime, Category: expensesdomain.CategoryCode(input.CategoryCode),
		TotalPaid: input.AmountCents, PaymentMethod: expensesdomain.PaymentMethod(input.PaymentMethod), HasCFDI: input.HasCFDI, PaidOn: input.PaidOn,
	})
	if err != nil {
		return domain.AdviceFacts{}, adviceFactsError(err)
	}
	return domain.AdviceFacts{
		Deductibility: domain.Deductibility(facts.Hint.Deductibility), DefaultDeductible: facts.Hint.DefaultDeductible,
		HasCFDI: input.HasCFDI, CashOverLimit: facts.CashOverLimit, CashLimitCents: facts.CashLimitCents,
		ElectronicPaymentOnly: facts.ElectronicPaymentOnly, IVACreditable: facts.IVACreditable, RESICOPF: facts.RESICOPF,
		CategoryName: facts.CategoryName, Note: facts.Note, LegalBasis: facts.LegalBasis, Legend: facts.Legend,
	}, nil
}

type unavailableCategoryClassifier struct{}

func (unavailableCategoryClassifier) Classify(context.Context, string, []string, string) (aiassistusecase.Classification, domain.Usage, error) {
	return aiassistusecase.Classification{}, domain.Usage{}, domain.ErrUnavailable
}

type unavailableGroundedClassifier struct{}

func (unavailableGroundedClassifier) ClassifyGrounded(context.Context, string, string, []string, []aiassistusecase.GroundingPassage, string) (aiassistusecase.GroundedClassification, domain.Usage, error) {
	return aiassistusecase.GroundedClassification{}, domain.Usage{}, domain.ErrUnavailable
}

type unavailableActivityClassifier struct{}

func (unavailableActivityClassifier) SuggestActivities(context.Context, string, []string, string) ([]aiassistusecase.ActivityClassification, domain.Usage, error) {
	return nil, domain.Usage{}, domain.ErrUnavailable
}

type activityCatalogAdapter struct{ search activitydomain.ActivitySearch }

func (a activityCatalogAdapter) TopN(ctx context.Context, query string, limit int) ([]aiassistusecase.ActivityCandidate, error) {
	activities, err := a.search.TopN(ctx, query, limit)
	if err != nil {
		return nil, err
	}
	candidates := make([]aiassistusecase.ActivityCandidate, 0, len(activities))
	for _, activity := range activities {
		candidates = append(candidates, aiassistusecase.ActivityCandidate{Code: activity.Code, Description: activity.Description})
	}
	return candidates, nil
}

type taxpayerActivityLabelSanitizer struct{}

func (taxpayerActivityLabelSanitizer) SanitizeLabel(raw string) (string, error) {
	return taxpayerdomain.SanitizeEconomicActivityLabel(raw)
}

const aiassistUploadLimit = int64(upload.MaxUploadBytes + (64 << 10))

type categoryCodeAdapter struct {
	reader expensesusecase.CategoryCodeReader
}

func (a categoryCodeAdapter) Codes(ctx context.Context, userID string) ([]string, error) {
	return a.reader.CategoryCodes(ctx, userID)
}

type aiTaxpayerQueries interface {
	taxpayersusecase.TaxpayerProfileReader
	OwnsRFC(ctx context.Context, userID, rfc string) (bool, error)
}

type taxpayerRFCAdapter struct{ queries aiTaxpayerQueries }

func (a taxpayerRFCAdapter) Owns(ctx context.Context, userID, rfc string) (bool, error) {
	return a.queries.OwnsRFC(ctx, userID, rfc)
}

type unavailableDocumentReader struct{}

func (unavailableDocumentReader) Read(context.Context, domain.Document, string, []string) (domain.RawDraft, domain.Usage, error) {
	return domain.RawDraft{}, domain.Usage{}, domain.ErrUnavailable
}

func aiPrices(configured map[string]config.AIModelPrice) domain.PriceTable {
	prices := make(domain.PriceTable, len(configured))
	for model, price := range configured {
		prices[model] = domain.ModelPrice{Input: price.Input, Output: price.Output, CacheRead: price.CacheRead, CacheWrite: price.CacheWrite}
	}
	return prices
}

// adviceFactsError marks the expenses unknown-category field error (its
// shape is pinned by expenses TestAdviceFacts "unknown category") so the
// advisor answers incierto instead of a 400 on a field the client never sent.
func adviceFactsError(err error) error {
	var apiErr *apperr.Error
	if !errors.As(err, &apiErr) {
		return err
	}
	for _, field := range apiErr.Fields {
		if field.Field == "category_code" && field.Code == "unknown_category" {
			return fmt.Errorf("%w: %w", aiassistusecase.ErrAdviceCategoryUnknown, err)
		}
	}
	return err
}
