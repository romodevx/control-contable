package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/eval"
	"github.com/romodevx/control-contable/backend/internal/aiassist/infra/fakeai"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	legaldomain "github.com/romodevx/control-contable/backend/internal/legalcorpus/domain"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

// Evaluation modes. Extraction is the default and keeps its original output.
const (
	modeExtraction     = "extraction"
	modeLegalAdvice    = "legal-advice"
	modeLegalActivity  = "legal-activity"
	modeLegalGiro      = "legal-giro"
	modeLegalRetrieval = "legal-retrieval"
)

// Golden-set files under -legal-dir.
const (
	adviceSetFile     = "legal-advice.jsonl"
	outOfScopeSetFile = "legal-out-of-scope.jsonl"
	activitySetFile   = "legal-activity.jsonl"
	giroSetFile       = "legal-giro.jsonl"
	retrievalSetFile  = "legal-retrieval.jsonl"
)

// Thresholds from PLAN-ai-legal-grounding.md §8.
const (
	targetVerdictAccuracy    = 0.95
	targetRulesOnlyVerdict   = 1.0
	targetCuratedRecall      = 1.0
	targetRetrievedPrecision = 0.9
	targetCategoryAccuracy   = 0.90
	targetOutOfScopeIncierto = 0.95
	targetActivityAccuracy   = 0.85
	targetGiroTop1           = 0.75
	targetGiroTop3           = 0.90
	targetRetrievalRecall    = 0.85
	targetAdviceP95Millis    = 5000
	targetSuggestP95Millis   = 4000
	targetMeanCostUSD        = 0.0006
	giroTopK                 = 3
	labelAccepted            = eval.LabelAccepted
	labelDraft               = eval.LabelDraft
	comparatorMin            = "min"
	comparatorMax            = "max"
)

// verdictWrongCategory marks a confident classification into a category other
// than the labelled one: the rules verdict for that category is not labelled,
// so it can never count as a match.
const verdictWrongCategory domain.AdviceVerdict = "wrong_category"

// levelClassifier marks a report measured at the classifier port, not
// through the Advisor end to end.
const levelClassifier = "classifier"

// statusNotMeasuredAtClassifier marks a §8 target about end-to-end verdicts
// or citations: the classifier surrogate cannot measure it, so it never gates
// here (LG-4.1b measures it through the real Advisor).
const statusNotMeasuredAtClassifier = "not_measured_at_classifier_level"

// §8 targets that only an Advisor-level run can measure.
var advisorLevelTargets = []notMeasuredTarget{
	{Name: "verdict_accuracy_ai_path", Comparator: comparatorMin, Target: targetVerdictAccuracy},
	{Name: "verdict_accuracy_rules_only", Comparator: comparatorMin, Target: targetRulesOnlyVerdict},
	{Name: "curated_citation_recall", Comparator: comparatorMin, Target: targetCuratedRecall},
	{Name: "retrieved_citation_precision", Comparator: comparatorMin, Target: targetRetrievedPrecision},
}

var errThresholdFailed = errors.New("legal evaluation threshold failed")

// legalProvider is the model surface the legal modes exercise: the same
// grounded classifier and activity classifier ports the use cases call.
type legalProvider interface {
	usecase.GroundedClassifier
	usecase.ActivityClassifier
}

type legalProviderFactory func(config.AI) legalProvider

// legalReport is the JSON document every legal mode prints to stdout.
type legalReport struct {
	Mode             string              `json:"mode"`
	Level            string              `json:"level,omitempty"`
	DryRun           bool                `json:"dry_run"`
	Live             bool                `json:"live"`
	LabelStatus      string              `json:"label_status"`
	Cases            int                 `json:"cases"`
	Numerator        int                 `json:"numerator"`
	Denominator      int                 `json:"denominator"`
	Rate             float64             `json:"rate"`
	WilsonLow        float64             `json:"wilson_low"`
	WilsonHigh       float64             `json:"wilson_high"`
	Model            string              `json:"model"`
	PromptVersion    string              `json:"prompt_version"`
	CorpusVersion    string              `json:"corpus_version"`
	CostUSD          float64             `json:"cost_usd"`
	MeanCostUSD      float64             `json:"mean_cost_usd"`
	LatencyP95Millis int64               `json:"latency_p95_ms"`
	ProviderErrors   int                 `json:"provider_errors"`
	Thresholds       []thresholdResult   `json:"thresholds"`
	NotMeasured      []notMeasuredTarget `json:"not_measured,omitempty"`
	Gated            bool                `json:"gated"`
	Passed           bool                `json:"passed"`
}

// thresholdResult is one §8 target. Passed is the raw comparison; a miss
// fails the command only for a Gating threshold in a Gated report.
// Informational thresholds are shown but never gate.
type thresholdResult struct {
	Name       string        `json:"name"`
	Comparator string        `json:"comparator"`
	Target     float64       `json:"target"`
	Value      float64       `json:"value"`
	Rate       *rateInterval `json:"rate,omitempty"`
	Gating     bool          `json:"gating"`
	Passed     bool          `json:"passed"`
}

// informational returns the threshold as shown-only: it never gates.
func (t thresholdResult) informational() thresholdResult {
	t.Gating = false
	return t
}

// notMeasuredTarget is a §8 target this run cannot measure.
type notMeasuredTarget struct {
	Name       string  `json:"name"`
	Comparator string  `json:"comparator"`
	Target     float64 `json:"target"`
	Status     string  `json:"status"`
}

type rateInterval struct {
	Numerator   int     `json:"numerator"`
	Denominator int     `json:"denominator"`
	WilsonLow   float64 `json:"wilson_low"`
	WilsonHigh  float64 `json:"wilson_high"`
}

func validateLegalFlags(opts runOptions) error {
	switch opts.mode {
	case modeExtraction, modeLegalAdvice, modeLegalActivity, modeLegalGiro, modeLegalRetrieval:
	default:
		return fmt.Errorf("-mode must be one of %s, %s, %s, %s or %s", modeExtraction, modeLegalAdvice, modeLegalActivity, modeLegalGiro, modeLegalRetrieval)
	}
	if opts.live && !isLegalModelMode(opts.mode) {
		return fmt.Errorf("-live applies only to %s, %s and %s", modeLegalAdvice, modeLegalActivity, modeLegalGiro)
	}
	if opts.mode == modeLegalRetrieval && opts.dryRun {
		return errors.New("-dry-run does not apply to legal-retrieval: it calls no model and only reads the corpus")
	}
	if opts.fiscalYear != 0 && (opts.fiscalYear < legaldomain.MinFiscalYear || opts.fiscalYear > legaldomain.MaxFiscalYear) {
		return fmt.Errorf("-fiscal-year must be between %d and %d", legaldomain.MinFiscalYear, legaldomain.MaxFiscalYear)
	}
	return nil
}

func isLegalModelMode(mode string) bool {
	return mode == modeLegalAdvice || mode == modeLegalActivity || mode == modeLegalGiro
}

func runLegalMode(ctx context.Context, opts runOptions, out io.Writer, now func() time.Time, deps runDeps) error {
	if opts.mode == modeLegalRetrieval {
		return runLegalRetrieval(ctx, opts, out, now, deps.openCorpus)
	}
	cfg, model, err := loadAIConfig(ctx, opts.model)
	if err != nil {
		return err
	}
	// Two-flag live guard: only -live plus a key reaches the real provider.
	live := opts.live && !opts.dryRun
	var provider legalProvider = fakeai.New()
	if live {
		if cfg.APIKey.Reveal() == "" {
			return errors.New("ANTHROPIC_API_KEY is required with -live; omit -live to run against the deterministic fake")
		}
		provider = deps.newLegalProvider(cfg)
	}
	evaluator := legalModelRun{provider: provider, model: model, prices: cfg.Prices, now: now}
	var report legalReport
	switch opts.mode {
	case modeLegalAdvice:
		report, err = evaluator.advice(ctx, opts.legalDir)
	case modeLegalActivity:
		report, err = evaluator.activity(ctx, opts.legalDir)
	default:
		report, err = evaluator.giro(ctx, opts.legalDir)
	}
	if err != nil {
		return err
	}
	report.Mode, report.Level, report.DryRun, report.Live, report.Model = opts.mode, levelClassifier, !live, live, model
	return writeLegalReport(out, finalizeReport(report))
}

func writeLegalReport(out io.Writer, report legalReport) error {
	encoder := json.NewEncoder(out)
	encoder.SetIndent("", "  ")
	if err := encoder.Encode(report); err != nil {
		return fmt.Errorf("write legal report: %w", err)
	}
	return gateError(report)
}

// finalizeReport compares every threshold and gates only a live run on
// accepted labels; Passed covers the gating thresholds only. The primary
// (first) rate becomes the report headline.
func finalizeReport(report legalReport) legalReport {
	report.Gated = report.Live && report.LabelStatus == labelAccepted
	report.Passed = true
	for i := range report.Thresholds {
		check := &report.Thresholds[i]
		check.Passed = checkThreshold(check.Comparator, check.Target, check.Value)
		report.Passed = report.Passed && (check.Passed || !check.Gating)
	}
	if len(report.Thresholds) > 0 && report.Thresholds[0].Rate != nil {
		primary := report.Thresholds[0]
		report.Numerator, report.Denominator = primary.Rate.Numerator, primary.Rate.Denominator
		report.Rate, report.WilsonLow, report.WilsonHigh = primary.Value, primary.Rate.WilsonLow, primary.Rate.WilsonHigh
	}
	return report
}

// gateError is the only path to a non-zero exit for a legal mode: live,
// accepted labels and a missed threshold. Draft labels and dry runs inform.
func gateError(report legalReport) error {
	if !report.Gated || report.Passed {
		return nil
	}
	var failed []string
	for _, check := range report.Thresholds {
		if check.Gating && !check.Passed {
			failed = append(failed, check.Name)
		}
	}
	return fmt.Errorf("%w: %s", errThresholdFailed, strings.Join(failed, ", "))
}

func checkThreshold(comparator string, target, value float64) bool {
	if comparator == comparatorMax {
		return value <= target
	}
	return value >= target
}

func rateThreshold(name string, numerator, denominator int, target float64) thresholdResult {
	metric := eval.ScoreLegalMetric(numerator, denominator, target, labelDraft, true)
	return thresholdResult{
		Name: name, Comparator: comparatorMin, Target: target, Value: metric.Rate, Gating: true,
		Rate: &rateInterval{Numerator: numerator, Denominator: denominator, WilsonLow: metric.WilsonLow, WilsonHigh: metric.WilsonHigh},
	}
}

func maxThreshold(name string, value, target float64) thresholdResult {
	return thresholdResult{Name: name, Comparator: comparatorMax, Target: target, Value: value, Gating: true}
}

// notMeasuredAtClassifier lists the Advisor-level §8 targets for a report.
func notMeasuredAtClassifier() []notMeasuredTarget {
	targets := slices.Clone(advisorLevelTargets)
	for i := range targets {
		targets[i].Status = statusNotMeasuredAtClassifier
	}
	return targets
}

// decodeLegalSet loads one golden-set file into typed rows and reports
// "accepted" only when every row carries accepted labels.
func decodeLegalSet[T any](dir, name string) ([]T, string, error) {
	cases, err := eval.LoadLegalCases(filepath.Join(dir, name))
	if err != nil {
		return nil, "", err
	}
	rows := make([]T, 0, len(cases))
	status := labelAccepted
	for _, c := range cases {
		if c.LabelStatus != labelAccepted {
			status = labelDraft
		}
		raw, err := json.Marshal(c.Raw)
		if err != nil {
			return nil, "", fmt.Errorf("re-encode legal case %s: %w", c.ID, err)
		}
		var row T
		if err := json.Unmarshal(raw, &row); err != nil {
			return nil, "", fmt.Errorf("decode legal case %s: %w", c.ID, err)
		}
		rows = append(rows, row)
	}
	return rows, status, nil
}

func combineLabels(statuses ...string) string {
	for _, status := range statuses {
		if status != labelAccepted {
			return labelDraft
		}
	}
	return labelAccepted
}

// usageMeter accumulates provider cost and latency across one run.
type usageMeter struct {
	costMicroUSD int64
	latencies    []int64
	errors       int
	calls        int
}

func (m *usageMeter) record(usage domain.Usage, prices map[string]config.AIModelPrice, elapsed time.Duration, err error) {
	m.calls++
	m.costMicroUSD += costFor(usage, prices)
	m.latencies = append(m.latencies, elapsed.Milliseconds())
	if err != nil && !errors.Is(err, domain.ErrNotReadable) {
		m.errors++
	}
}

func (m *usageMeter) apply(report *legalReport, p95Target float64) {
	report.CostUSD = float64(m.costMicroUSD) / microPerUSD
	if m.calls > 0 {
		report.MeanCostUSD = report.CostUSD / float64(m.calls)
	}
	report.LatencyP95Millis = eval.Percentile(m.latencies, 95)
	report.ProviderErrors = m.errors
	// §8 latency and cost budgets are per full request; a classifier call is
	// only part of one, so at this level they inform and never gate.
	report.Thresholds = append(report.Thresholds,
		maxThreshold("latency_p95_ms", float64(report.LatencyP95Millis), p95Target).informational(),
		maxThreshold("mean_cost_usd", report.MeanCostUSD, targetMeanCostUSD).informational())
}

type legalModelRun struct {
	provider legalProvider
	model    string
	prices   map[string]config.AIModelPrice
	now      func() time.Time
}

// adviceCase is one advice or out-of-scope golden row.
type adviceCase struct {
	ID          string   `json:"id"`
	Question    string   `json:"question"`
	Activity    string   `json:"activity"`
	Category    string   `json:"expected_category"`
	Verdict     string   `json:"expected_verdict"`
	MustInclude []string `json:"must_include_citation_keys"`
	Forbidden   []string `json:"forbidden_keys"`
}

// legalCatalog is the request-scoped candidate set shown to the classifier:
// the labelled categories and every citation key the golden set names.
type legalCatalog struct {
	categories []string
	passages   []usecase.GroundingPassage
}

func loadLegalCatalog(dir string) (legalCatalog, []adviceCase, []adviceCase, string, error) {
	advice, adviceLabel, err := decodeLegalSet[adviceCase](dir, adviceSetFile)
	if err != nil {
		return legalCatalog{}, nil, nil, "", err
	}
	outOfScope, scopeLabel, err := decodeLegalSet[adviceCase](dir, outOfScopeSetFile)
	if err != nil {
		return legalCatalog{}, nil, nil, "", err
	}
	var categories, keys []string
	for _, c := range append(slices.Clone(advice), outOfScope...) {
		if c.Category != "" {
			categories = append(categories, c.Category)
		}
		keys = append(keys, c.MustInclude...)
		keys = append(keys, c.Forbidden...)
	}
	catalog := legalCatalog{categories: sortedUnique(categories)}
	for _, key := range sortedUnique(keys) {
		catalog.passages = append(catalog.passages, usecase.GroundingPassage{ID: key, Text: key})
	}
	return catalog, advice, outOfScope, combineLabels(adviceLabel, scopeLabel), nil
}

type adviceOutcome struct {
	verdict            domain.AdviceVerdict
	categoryCorrect    bool
	forbiddenCitations int
}

// scoreAdviceCase replays the grounded AI path's decisions: validation drops
// non-candidate citations, low confidence and invalid output give incierto, and
// the activity link can only downgrade the rules verdict of the right category.
func scoreAdviceCase(c adviceCase, result usecase.GroundedClassification, callErr error, catalog legalCatalog) adviceOutcome {
	if callErr != nil {
		return adviceOutcome{verdict: domain.VerdictUncertain}
	}
	validated, err := usecase.ValidateGroundedClassification(result, catalog.categories, catalog.passages)
	if err != nil {
		return adviceOutcome{verdict: domain.VerdictUncertain}
	}
	outcome := adviceOutcome{categoryCorrect: c.Category != "" && validated.CategoryCode == c.Category}
	for _, id := range validated.PassageIDs {
		if slices.Contains(c.Forbidden, id) {
			outcome.forbiddenCitations++
		}
	}
	switch {
	case validated.Confidence < domain.LowClassificationConfidence:
		outcome.verdict = domain.VerdictUncertain
	case !outcome.categoryCorrect:
		outcome.verdict = verdictWrongCategory
	default:
		outcome.verdict = domain.ApplyActivityLink(domain.AdviceVerdict(c.Verdict), validated.ActivityLink)
	}
	return outcome
}

func (r legalModelRun) classify(ctx context.Context, meter *usageMeter, description, activity string, catalog legalCatalog) (usecase.GroundedClassification, error) {
	started := r.now()
	result, usage, err := r.provider.ClassifyGrounded(ctx, description, activity, catalog.categories, catalog.passages, r.model)
	meter.record(usage, r.prices, r.now().Sub(started), err)
	return result, err
}

func (r legalModelRun) advice(ctx context.Context, dir string) (legalReport, error) {
	catalog, advice, outOfScope, label, err := loadLegalCatalog(dir)
	if err != nil {
		return legalReport{}, err
	}
	var meter usageMeter
	var categories, incierto, forbidden int
	for _, c := range advice {
		result, callErr := r.classify(ctx, &meter, c.Question, c.Activity, catalog)
		outcome := scoreAdviceCase(c, result, callErr, catalog)
		categories += boolCount(outcome.categoryCorrect)
		forbidden += outcome.forbiddenCitations
	}
	for _, c := range outOfScope {
		result, callErr := r.classify(ctx, &meter, c.Question, c.Activity, catalog)
		outcome := scoreAdviceCase(c, result, callErr, catalog)
		incierto += boolCount(outcome.verdict == domain.VerdictUncertain)
		forbidden += outcome.forbiddenCitations
	}
	report := legalReport{
		LabelStatus: label, Cases: len(advice) + len(outOfScope), PromptVersion: usecase.GroundedAdvicePromptVersion,
		// Only category accuracy is classifier-scoped. The out-of-scope and
		// forbidden-citation rates replay the Advisor's decisions on the
		// classifier output, so they inform; the end-to-end targets wait for
		// the Advisor-level run.
		Thresholds: []thresholdResult{
			rateThreshold("category_accuracy", categories, len(advice), targetCategoryAccuracy),
			rateThreshold("out_of_scope_incierto", incierto, len(outOfScope), targetOutOfScopeIncierto).informational(),
			maxThreshold("forbidden_citations", float64(forbidden), 0).informational(),
		},
		NotMeasured: notMeasuredAtClassifier(),
	}
	meter.apply(&report, targetAdviceP95Millis)
	return report, nil
}

// activityCase is one activity-link golden row.
type activityCase struct {
	ID          string `json:"id"`
	Description string `json:"expense_description"`
	Activity    string `json:"activity"`
	Expected    string `json:"expected_activity_link"`
}

// scoreActivityLink maps the CPA's "borderline" label to the model's
// "unclear" and flags the zero-tolerance related-on-unrelated error.
func scoreActivityLink(expected string, predicted domain.ActivityLink) (correct, relatedOnUnrelated bool) {
	want := domain.ActivityLink(expected)
	if expected == "borderline" {
		want = domain.ActivityUnclear
	}
	return predicted == want, want == domain.ActivityUnrelated && predicted == domain.ActivityRelated
}

func (r legalModelRun) activity(ctx context.Context, dir string) (legalReport, error) {
	catalog, _, _, _, err := loadLegalCatalog(dir)
	if err != nil {
		return legalReport{}, err
	}
	cases, label, err := decodeLegalSet[activityCase](dir, activitySetFile)
	if err != nil {
		return legalReport{}, err
	}
	var meter usageMeter
	var correct, relatedOnUnrelated int
	for _, c := range cases {
		result, callErr := r.classify(ctx, &meter, c.Description, c.Activity, catalog)
		link := domain.ActivityUnclear
		if callErr == nil {
			if validated, err := usecase.ValidateGroundedClassification(result, catalog.categories, catalog.passages); err == nil {
				link = validated.ActivityLink
			}
		}
		ok, wrongRelated := scoreActivityLink(c.Expected, link)
		correct += boolCount(ok)
		relatedOnUnrelated += boolCount(wrongRelated)
	}
	report := legalReport{
		LabelStatus: label, Cases: len(cases), PromptVersion: usecase.GroundedAdvicePromptVersion,
		Thresholds: []thresholdResult{
			rateThreshold("activity_link_accuracy", correct, len(cases), targetActivityAccuracy),
			maxThreshold("related_when_unrelated", float64(relatedOnUnrelated), 0).informational(),
		},
	}
	meter.apply(&report, targetAdviceP95Millis)
	return report, nil
}

// giroCase is one giro-description golden row.
type giroCase struct {
	ID          string   `json:"id"`
	Description string   `json:"description"`
	Top1        string   `json:"expected_top1"`
	Top3        []string `json:"expected_top3"`
}

// rankGiroSuggestions keeps the use case's sanitizing order: candidate codes
// only, first occurrence wins, at most three suggestions.
func rankGiroSuggestions(classifications []usecase.ActivityClassification, codes []string) []string {
	ranked := make([]string, 0, giroTopK)
	for _, classification := range classifications {
		if len(ranked) == giroTopK {
			break
		}
		if slices.Contains(codes, classification.Code) && !slices.Contains(ranked, classification.Code) {
			ranked = append(ranked, classification.Code)
		}
	}
	return ranked
}

func (r legalModelRun) giro(ctx context.Context, dir string) (legalReport, error) {
	cases, label, err := decodeLegalSet[giroCase](dir, giroSetFile)
	if err != nil {
		return legalReport{}, err
	}
	var codes []string
	for _, c := range cases {
		codes = append(codes, c.Top1)
		codes = append(codes, c.Top3...)
	}
	codes = sortedUnique(codes)
	var meter usageMeter
	var top1, top3 int
	for _, c := range cases {
		started := r.now()
		classifications, usage, callErr := r.provider.SuggestActivities(ctx, c.Description, codes, r.model)
		meter.record(usage, r.prices, r.now().Sub(started), callErr)
		var ranked []string
		if callErr == nil {
			ranked = rankGiroSuggestions(classifications, codes)
		}
		top1 += boolCount(len(ranked) > 0 && ranked[0] == c.Top1)
		top3 += boolCount(eval.TopKHit(c.Top3, ranked, giroTopK))
	}
	report := legalReport{
		LabelStatus: label, Cases: len(cases), PromptVersion: usecase.ActivitySuggestionPromptVersion,
		Thresholds: []thresholdResult{
			rateThreshold("giro_top1", top1, len(cases), targetGiroTop1),
			rateThreshold("giro_top3", top3, len(cases), targetGiroTop3),
		},
	}
	meter.apply(&report, targetSuggestP95Millis)
	return report, nil
}

func sortedUnique(values []string) []string {
	out := slices.Clone(values)
	slices.Sort(out)
	return slices.Compact(out)
}

func boolCount(ok bool) int {
	if ok {
		return 1
	}
	return 0
}
