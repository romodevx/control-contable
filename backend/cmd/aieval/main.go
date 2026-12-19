// Package main runs the AI evaluation harness: document extraction (the
// default) and the legal grounding modes (-mode legal-advice, legal-activity,
// legal-giro and legal-retrieval).
package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/eval"
	"github.com/romodevx/control-contable/backend/internal/aiassist/infra/anthropicai"
	"github.com/romodevx/control-contable/backend/internal/aiassist/infra/upload"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	"github.com/romodevx/control-contable/backend/internal/kernel/fiscal"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

const (
	inputTokensPerDocument  = 3000
	outputTokensPerDocument = 1024
	microPerUSD             = 1_000_000
)

type fixture struct {
	ID     string                     `json:"id"`
	Kind   string                     `json:"kind"`
	Fields map[string]json.RawMessage `json:"fields"`
}

type evalCase struct {
	ID, Path string
	Truth    fixture
}

type readerFactory func(config.AI) usecase.DocumentReader

// runDeps holds the constructors main wires; tests replace them so no test can
// reach the Anthropic API or a database it did not ask for.
type runDeps struct {
	newReader        readerFactory
	newLegalProvider legalProviderFactory
	openCorpus       corpusOpener
}

func main() {
	deps := runDeps{
		newReader:        func(cfg config.AI) usecase.DocumentReader { return anthropicai.New(cfg) },
		newLegalProvider: func(cfg config.AI) legalProvider { return anthropicai.New(cfg) },
		openCorpus:       openPostgresCorpus,
	}
	if err := run(context.Background(), os.Args[1:], os.Stdout, time.Now, deps); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(ctx context.Context, args []string, out io.Writer, now func() time.Time, deps runDeps) error {
	opts, err := parseFlags(args)
	if err != nil {
		return err
	}
	if opts.mode != modeExtraction {
		return runLegalMode(ctx, opts, out, now, deps)
	}
	return runExtraction(ctx, opts, out, now, deps.newReader)
}

func runExtraction(ctx context.Context, opts runOptions, out io.Writer, now func() time.Time, newReader readerFactory) error {
	cfg, model, err := loadAIConfig(ctx, opts.model)
	if err != nil {
		return err
	}
	cases, err := loadCases(opts.dir, opts.limit)
	if err != nil {
		return err
	}
	if opts.dryRun {
		return printDryRun(out, cases, model, cfg, opts.escalation)
	}
	if cfg.APIKey.Reveal() == "" {
		return errors.New("ANTHROPIC_API_KEY is required; use -dry-run to preview without API calls")
	}
	today, err := fiscal.ParseDate(now().Format("2006-01-02"))
	if err != nil {
		return fmt.Errorf("parse current date for evaluation: %w", err)
	}
	reader := newReader(cfg)
	return runCases(ctx, out, cases, model, cfg, opts.escalation, today, now, reader)
}

type runOptions struct {
	dir        string
	model      string
	limit      int
	dryRun     bool
	escalation bool
	mode       string
	live       bool
	legalDir   string
	fiscalYear int
}

func parseFlags(args []string) (runOptions, error) {
	var opts runOptions
	flags := flag.NewFlagSet("aieval", flag.ContinueOnError)
	flags.StringVar(&opts.dir, "dir", "internal/aiassist/eval/testdata", "fixture directory")
	flags.StringVar(&opts.model, "model", "", "primary extraction model (defaults to AI_EXTRACT_MODEL)")
	flags.BoolVar(&opts.escalation, "escalation", false, "retry failed validation with AI_ESCALATION_MODEL")
	flags.IntVar(&opts.limit, "limit", 0, "maximum cases to run (0 means all)")
	flags.BoolVar(&opts.dryRun, "dry-run", false, "list fixtures and estimate maximum token cost without API calls")
	flags.StringVar(&opts.mode, "mode", modeExtraction, "evaluation mode: extraction, legal-advice, legal-activity, legal-giro or legal-retrieval")
	flags.BoolVar(&opts.live, "live", false, "legal model modes only: call the real provider (also requires ANTHROPIC_API_KEY)")
	flags.StringVar(&opts.legalDir, "legal-dir", "internal/aiassist/eval/testdata/legal", "legal golden-set directory")
	flags.IntVar(&opts.fiscalYear, "fiscal-year", 0, "legal-retrieval default fiscal year for cases without fiscal_year (0 means the current year)")
	if err := flags.Parse(args); err != nil {
		return opts, err
	}
	if flags.NArg() != 0 {
		return opts, errors.New("unexpected positional arguments")
	}
	if opts.limit < 0 {
		return opts, errors.New("-limit must not be negative")
	}
	return opts, validateLegalFlags(opts)
}

func loadAIConfig(ctx context.Context, requestedModel string) (config.AI, string, error) {
	lookup := config.Lookup(os.LookupEnv)
	cfg, err := config.LoadAI(ctx, lookup, config.NewEnvSecrets(lookup))
	if err != nil {
		return config.AI{}, "", fmt.Errorf("load AI configuration: %w", err)
	}
	model := strings.TrimSpace(requestedModel)
	if model == "" {
		model = cfg.ExtractModel
	}
	if model == "" {
		return config.AI{}, "", errors.New("AI_EXTRACT_MODEL must not be empty")
	}
	return cfg, model, nil
}

func loadCases(dir string, limit int) ([]evalCase, error) {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return nil, fmt.Errorf("read fixture directory: %w", err)
	}
	var cases []evalCase
	for _, entry := range entries {
		if entry.IsDir() || !strings.HasSuffix(entry.Name(), ".truth.json") {
			continue
		}
		c, err := loadCase(dir, entry.Name())
		if err != nil {
			return nil, err
		}
		cases = append(cases, c)
	}
	if len(cases) == 0 {
		return nil, fs.ErrNotExist
	}
	if limit > 0 && len(cases) > limit {
		cases = cases[:limit]
	}
	return cases, nil
}

func loadCase(dir, truthName string) (evalCase, error) {
	id := strings.TrimSuffix(truthName, ".truth.json")
	b, err := os.ReadFile(filepath.Join(dir, truthName)) // #nosec G304 -- enumerated fixture filename.
	if err != nil {
		return evalCase{}, fmt.Errorf("read truth for %s: %w", id, err)
	}
	var truth fixture
	if err := json.Unmarshal(b, &truth); err != nil || truth.ID != id {
		return evalCase{}, fmt.Errorf("invalid truth fixture %s", id)
	}
	path, err := findDocument(dir, id)
	if err != nil {
		return evalCase{}, err
	}
	return evalCase{ID: id, Path: path, Truth: truth}, nil
}

func findDocument(dir, id string) (string, error) {
	for _, extension := range []string{".png", ".jpg", ".pdf"} {
		candidate := filepath.Join(dir, id+extension)
		if _, err := os.Stat(candidate); err == nil {
			return candidate, nil
		}
	}
	return "", fmt.Errorf("document missing for case %s", id)
}

func runCases(ctx context.Context, out io.Writer, cases []evalCase, model string, cfg config.AI, escalation bool, today fiscal.Date, now func() time.Time, reader usecase.DocumentReader) error {
	results := make([]eval.ScoredCase, 0, len(cases))
	fmt.Fprintln(out, "case\tkind\tinput_tokens\toutput_tokens\tcache_read_tokens\tcache_write_tokens\tcost_usd\tlatency_ms\tescalated\tstatus")
	for _, c := range cases {
		result, usage, status, err := runCase(ctx, c, model, cfg, escalation, today, now, reader)
		if err != nil {
			return err
		}
		results = append(results, result)
		reportCase(out, c, usage, result, status)
	}
	printSummary(out, results)
	return nil
}

func runCase(ctx context.Context, c evalCase, model string, cfg config.AI, escalation bool, today fiscal.Date, now func() time.Time, reader usecase.DocumentReader) (eval.ScoredCase, domain.Usage, string, error) {
	document, err := prepare(c)
	if err != nil {
		return eval.ScoredCase{}, domain.Usage{}, "", fmt.Errorf("prepare case %s: %w", c.ID, err)
	}
	started := now()
	raw, usage, readErr := reader.Read(ctx, document, model, nil)
	status := "ok"
	didEscalate := false
	if readErr != nil {
		status = "error"
		raw = domain.RawDraft{}
	}
	cost := costFor(usage, cfg.Prices)
	if escalation && (readErr != nil || validationFailures(raw, today) > 0) {
		didEscalate = true
		raw, usage, cost, readErr = escalate(ctx, reader, document, cfg, raw, usage, cost)
		if readErr != nil {
			status = "error"
		}
	}
	result, err := scoreCase(c, raw, cost, status == "error", today, now().Sub(started).Milliseconds())
	result.Escalated = didEscalate
	return result, usage, status, err
}

func validationFailures(raw domain.RawDraft, today fiscal.Date) int {
	_, _, failures := domain.ValidateDraft(raw, nil, today)
	return failures
}

func escalate(ctx context.Context, reader usecase.DocumentReader, document domain.Document, cfg config.AI, raw domain.RawDraft, usage domain.Usage, cost int64) (domain.RawDraft, domain.Usage, int64, error) {
	nextRaw, nextUsage, err := reader.Read(ctx, document, cfg.EscalationModel, nil)
	cost += costFor(nextUsage, cfg.Prices)
	usage = combineUsage(usage, nextUsage)
	if err != nil {
		return raw, usage, cost, err
	}
	return nextRaw, usage, cost, nil
}

func combineUsage(total, next domain.Usage) domain.Usage {
	total.InputTokens += next.InputTokens
	total.OutputTokens += next.OutputTokens
	total.CacheReadTokens += next.CacheReadTokens
	total.CacheCreationTokens += next.CacheCreationTokens
	return total
}

func scoreCase(c evalCase, raw domain.RawDraft, cost int64, providerError bool, today fiscal.Date, latency int64) (eval.ScoredCase, error) {
	validated, _, _ := domain.ValidateDraft(raw, nil, today)
	actuals := eval.Values(validated)
	results := make(map[string]eval.FieldResult, len(eval.Fields))
	for _, field := range eval.Fields {
		result, err := scoreField(c, field, actuals[field])
		if err != nil {
			return eval.ScoredCase{}, err
		}
		if providerError {
			result.Correct = false
		}
		results[field] = result
	}
	return eval.ScoredCase{ID: c.ID, Kind: c.Truth.Kind, Fields: results, CostMicroUSD: cost, LatencyMillis: latency}, nil
}

func scoreField(c evalCase, field string, actual any) (eval.FieldResult, error) {
	raw, ok := c.Truth.Fields[field]
	if !ok {
		return eval.FieldResult{}, fmt.Errorf("fixture %s missing field %s", c.ID, field)
	}
	want, err := decodeValue(raw)
	if err != nil {
		return eval.FieldResult{}, fmt.Errorf("fixture %s has invalid truth field %s: %w", c.ID, field, err)
	}
	return eval.FieldResult{Expected: want, Actual: actual, Correct: eval.CompareField(field, want, actual)}, nil
}

func prepare(c evalCase) (domain.Document, error) {
	b, err := os.ReadFile(c.Path)
	if err != nil {
		return domain.Document{}, err
	}
	switch filepath.Ext(c.Path) {
	case ".png":
		return upload.PrepareImage(domain.DocumentPNG, b)
	case ".jpg":
		return upload.PrepareImage(domain.DocumentJPEG, b)
	case ".pdf":
		if err := upload.CheckPDF(b); err != nil {
			return domain.Document{}, err
		}
		return domain.Document{Kind: domain.DocumentPDF, Bytes: b}, nil
	default:
		return domain.Document{}, domain.ErrUnsupportedFile
	}
}

func decodeValue(raw json.RawMessage) (any, error) {
	if string(raw) == "null" {
		return nil, nil
	}
	var value any
	decoder := json.NewDecoder(strings.NewReader(string(raw)))
	decoder.UseNumber()
	if err := decoder.Decode(&value); err != nil {
		return nil, err
	}
	if number, ok := value.(json.Number); ok {
		integer, err := number.Int64()
		if err != nil {
			return nil, err
		}
		return integer, nil
	}
	return value, nil
}

func costFor(usage domain.Usage, prices map[string]config.AIModelPrice) int64 {
	price := prices[usage.Model]
	return domain.CostMicroUSD(usage, domain.PriceTable{usage.Model: {Input: price.Input, Output: price.Output, CacheRead: price.CacheRead, CacheWrite: price.CacheWrite}})
}

func printDryRun(out io.Writer, cases []evalCase, model string, cfg config.AI, escalation bool) error {
	fmt.Fprintln(out, "case\tkind\tfile\tbytes")
	var totalBytes int64
	for _, c := range cases {
		info, err := os.Stat(c.Path)
		if err != nil {
			return fmt.Errorf("stat fixture %s: %w", c.ID, err)
		}
		totalBytes += info.Size()
		fmt.Fprintf(out, "%s\t%s\t%s\t%d\n", c.ID, c.Truth.Kind, filepath.Base(c.Path), info.Size())
	}
	usage := estimateUsage(len(cases), model, escalation)
	cost := costFor(usage, cfg.Prices)
	fmt.Fprintf(out, "documents=%d bytes=%d estimated_max_input_tokens=%d estimated_max_output_tokens=%d estimated_max_cost_usd=%.6f model=%s\n", len(cases), totalBytes, usage.InputTokens, usage.OutputTokens, float64(cost)/microPerUSD, model)
	return printEscalationEstimate(out, usage, cost, cfg, escalation)
}

func estimateUsage(count int, model string, escalation bool) domain.Usage {
	multiplier := int64(1)
	if escalation {
		multiplier = 2
	}
	return domain.Usage{Model: model, InputTokens: int64(count) * inputTokensPerDocument * multiplier, OutputTokens: int64(count) * outputTokensPerDocument * multiplier}
}

func printEscalationEstimate(out io.Writer, usage domain.Usage, cost int64, cfg config.AI, escalation bool) error {
	if !escalation {
		return nil
	}
	escalationUsage := usage
	escalationUsage.Model = cfg.EscalationModel
	_, err := fmt.Fprintf(out, "escalation_model=%s estimated_max_total_cost_usd=%.6f\n", cfg.EscalationModel, float64(cost+costFor(escalationUsage, cfg.Prices))/microPerUSD)
	return err
}

func reportCase(out io.Writer, c evalCase, usage domain.Usage, result eval.ScoredCase, status string) {
	fmt.Fprintf(out, "%s\t%s\t%d\t%d\t%d\t%d\t%.6f\t%d\t%t\t%s\n", c.ID, c.Truth.Kind, usage.InputTokens, usage.OutputTokens, usage.CacheReadTokens, usage.CacheCreationTokens, float64(result.CostMicroUSD)/microPerUSD, result.LatencyMillis, result.Escalated, status)
}

func printSummary(out io.Writer, cases []eval.ScoredCase) {
	groups := map[string][]eval.ScoredCase{"all": cases}
	for _, item := range cases {
		groups[item.Kind] = append(groups[item.Kind], item)
		if item.Kind == "photo" || item.Kind == "receipt" {
			groups["photo-like"] = append(groups["photo-like"], item)
		}
	}
	kinds := []string{"all", "clean", "photo-like", "photo", "receipt", "pdf"}
	fmt.Fprintln(out, "\nset\tfield\taccuracy\tcorrect/total\tnull_recall\tnull_found/expected")
	for _, kind := range kinds {
		reportGroup(out, groups, kind)
	}
	reportTotals(out, cases)
}

func reportGroup(out io.Writer, groups map[string][]eval.ScoredCase, kind string) {
	set, exists := groups[kind]
	if !exists {
		return
	}
	summary := eval.Aggregate(set)
	for _, field := range eval.Fields {
		stats := summary.Fields[field]
		fmt.Fprintf(out, "%s\t%s\t%.1f%%\t%d/%d\t%.1f%%\t%d/%d\n", kind, field, stats.Accuracy(), stats.Correct, stats.Total, stats.NullRecall(), stats.NullCorrect, stats.NullTotal)
	}
}

func reportTotals(out io.Writer, cases []eval.ScoredCase) {
	summary := eval.Aggregate(cases)
	average := 0.0
	if summary.Documents > 0 {
		average = float64(summary.CostMicroUSD) / float64(summary.Documents) / microPerUSD
	}
	fmt.Fprintf(out, "\nescalation_rate=%.1f%% (%d/%d) total_cost_usd=%.6f average_cost_per_document_usd=%.6f p50_latency_ms=%d p95_latency_ms=%d\n", eval.Rate(summary.Escalated, summary.Documents), summary.Escalated, summary.Documents, float64(summary.CostMicroUSD)/microPerUSD, average, eval.Percentile(summary.Latencies, 50), eval.Percentile(summary.Latencies, 95))
}
