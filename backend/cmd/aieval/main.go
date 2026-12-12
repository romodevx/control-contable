// Package main runs the AI extraction evaluation harness.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/eval"
	"github.com/romodevx/control-contable/backend/internal/aiassist/infra/anthropicai"
	"github.com/romodevx/control-contable/backend/internal/aiassist/infra/upload"
	"github.com/romodevx/control-contable/backend/internal/kernel/fiscal"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
)

type fixture struct {
	ID     string                     `json:"id"`
	Kind   string                     `json:"kind"`
	Fields map[string]json.RawMessage `json:"fields"`
}

func main() {
	if err := run(context.Background(), os.Args[1:], os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(ctx context.Context, args []string, out *os.File) error {
	flags := flag.NewFlagSet("aieval", flag.ContinueOnError)
	dir := flags.String("dir", "internal/aiassist/eval/testdata", "fixture directory")
	model := flags.String("model", "", "primary extraction model (defaults to AI_EXTRACT_MODEL)")
	escalation := flags.Bool("escalation", false, "retry failed validation with AI_ESCALATION_MODEL")
	limit := flags.Int("limit", 0, "maximum cases to run (0 means all)")
	dryRun := flags.Bool("dry-run", false, "list fixtures and estimate maximum token cost without API calls")
	if err := flags.Parse(args); err != nil {
		return err
	}
	if flags.NArg() != 0 {
		return errors.New("unexpected positional arguments")
	}
	if *limit < 0 {
		return errors.New("-limit must not be negative")
	}

	lookup := config.Lookup(os.LookupEnv)
	cfg, err := config.LoadAI(ctx, lookup, config.NewEnvSecrets(lookup))
	if err != nil {
		return fmt.Errorf("load AI configuration: %w", err)
	}
	primary := strings.TrimSpace(*model)
	if primary == "" {
		primary = cfg.ExtractModel
	}
	if primary == "" {
		return errors.New("AI_EXTRACT_MODEL must not be empty")
	}
	if !*dryRun && cfg.APIKey.Reveal() == "" {
		return errors.New("ANTHROPIC_API_KEY is required; use -dry-run to preview without API calls")
	}

	cases, err := loadFixtures(*dir)
	if err != nil {
		return err
	}
	if *limit > 0 && len(cases) > *limit {
		cases = cases[:*limit]
	}
	if *dryRun {
		return printDryRun(out, cases, primary, cfg, *escalation)
	}

	reader := anthropicai.New(cfg)
	today, err := fiscal.ParseDate(time.Now().Format("2006-01-02"))
	if err != nil {
		return err
	}
	scored := make([]eval.ScoredCase, 0, len(cases))
	fmt.Fprintln(out, "case\tkind\tinput_tokens\toutput_tokens\tcache_read_tokens\tcache_write_tokens\tcost_usd\tlatency_ms\tescalated\tstatus")
	for _, c := range cases {
		document, err := prepare(c)
		if err != nil {
			return fmt.Errorf("prepare case %s: unsupported fixture", c.ID)
		}
		started := time.Now()
		raw, usage, readErr := reader.Read(ctx, document, primary, nil)
		cost := costFor(usage, cfg.Prices)
		finalRaw := raw
		_, _, failures := domain.ValidateDraft(raw, nil, today)
		escalated := false
		status := "ok"
		if readErr != nil {
			status = "error"
			failures = 1
		}
		if *escalation && failures > 0 {
			escalated = true
			escalatedRaw, escalatedUsage, escalateErr := reader.Read(ctx, document, cfg.EscalationModel, nil)
			cost += costFor(escalatedUsage, cfg.Prices)
			usage.InputTokens += escalatedUsage.InputTokens
			usage.OutputTokens += escalatedUsage.OutputTokens
			usage.CacheReadTokens += escalatedUsage.CacheReadTokens
			usage.CacheCreationTokens += escalatedUsage.CacheCreationTokens
			if escalateErr == nil {
				finalRaw = escalatedRaw
			} else {
				status = "error"
			}
		}
		validated, _, _ := domain.ValidateDraft(finalRaw, nil, today)
		latency := time.Since(started).Milliseconds()
		results := make(map[string]eval.FieldResult, len(eval.Fields))
		actuals := eval.Values(validated)
		for _, field := range eval.Fields {
			expected, ok := c.Truth.Fields[field]
			if !ok {
				return fmt.Errorf("fixture %s missing field %s", c.ID, field)
			}
			want, err := decodeValue(expected)
			if err != nil {
				return fmt.Errorf("fixture %s has invalid truth", c.ID)
			}
			actual := actuals[field]
			results[field] = eval.FieldResult{Expected: want, Actual: actual, Correct: eval.CompareField(field, want, actual)}
		}
		scored = append(scored, eval.ScoredCase{ID: c.ID, Kind: c.Truth.Kind, Fields: results, CostMicroUSD: cost, LatencyMillis: latency, Escalated: escalated})
		fmt.Fprintf(out, "%s\t%s\t%d\t%d\t%d\t%d\t%.6f\t%d\t%t\t%s\n", c.ID, c.Truth.Kind, usage.InputTokens, usage.OutputTokens, usage.CacheReadTokens, usage.CacheCreationTokens, float64(cost)/1_000_000, latency, escalated, status)
	}
	printSummary(out, scored)
	return nil
}

func loadFixtures(dir string) ([]struct {
	ID, Path string
	Truth    fixture
}, error) {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return nil, fmt.Errorf("read fixture directory: %w", err)
	}
	var cases []struct {
		ID, Path string
		Truth    fixture
	}
	for _, entry := range entries {
		name := entry.Name()
		if entry.IsDir() || !strings.HasSuffix(name, ".truth.json") {
			continue
		}
		id := strings.TrimSuffix(name, ".truth.json")
		b, err := os.ReadFile(filepath.Join(dir, name)) // #nosec G304 -- the fixture path is derived from the user-selected evaluation directory and enumerated filenames.
		if err != nil {
			return nil, fmt.Errorf("read truth for %s: %w", id, err)
		}
		var truth fixture
		if err := json.Unmarshal(b, &truth); err != nil || truth.ID != id {
			return nil, fmt.Errorf("invalid truth fixture %s", id)
		}
		var docPath string
		for _, extension := range []string{".png", ".jpg", ".pdf"} {
			candidate := filepath.Join(dir, id+extension)
			if _, err := os.Stat(candidate); err == nil {
				docPath = candidate
				break
			}
		}
		if docPath == "" {
			return nil, fmt.Errorf("document missing for case %s", id)
		}
		cases = append(cases, struct {
			ID, Path string
			Truth    fixture
		}{id, docPath, truth})
	}
	if len(cases) == 0 {
		return nil, fs.ErrNotExist
	}
	return cases, nil
}

func prepare(c struct {
	ID, Path string
	Truth    fixture
}) (domain.Document, error) {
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

func printDryRun(out *os.File, cases []struct {
	ID, Path string
	Truth    fixture
}, model string, cfg config.AI, escalation bool) error {
	fmt.Fprintln(out, "case\tkind\tfile\tbytes")
	var totalBytes int64
	for _, c := range cases {
		info, err := os.Stat(c.Path)
		if err != nil {
			return err
		}
		totalBytes += info.Size()
		fmt.Fprintf(out, "%s\t%s\t%s\t%d\n", c.ID, c.Truth.Kind, filepath.Base(c.Path), info.Size())
	}
	upperBound := int64(len(cases) * 3000)
	if escalation {
		upperBound *= 2
	}
	usage := domain.Usage{Model: model, InputTokens: upperBound, OutputTokens: int64(len(cases)) * 1024}
	if escalation {
		usage.OutputTokens *= 2
	}
	cost := costFor(usage, cfg.Prices)
	fmt.Fprintf(out, "documents=%d bytes=%d estimated_max_input_tokens=%d estimated_max_output_tokens=%d estimated_max_cost_usd=%.6f model=%s\n", len(cases), totalBytes, usage.InputTokens, usage.OutputTokens, float64(cost)/1_000_000, model)
	if escalation {
		escalationUsage := usage
		escalationUsage.Model = cfg.EscalationModel
		fmt.Fprintf(out, "escalation_model=%s estimated_max_total_cost_usd=%.6f\n", cfg.EscalationModel, float64(cost+costFor(escalationUsage, cfg.Prices))/1_000_000)
	}
	return nil
}

func printSummary(out *os.File, cases []eval.ScoredCase) {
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
		set, exists := groups[kind]
		if !exists {
			continue
		}
		summary := eval.Aggregate(set)
		for _, field := range eval.Fields {
			stats := summary.Fields[field]
			fmt.Fprintf(out, "%s\t%s\t%.1f%%\t%d/%d\t%.1f%%\t%d/%d\n", kind, field, stats.Accuracy(), stats.Correct, stats.Total, stats.NullRecall(), stats.NullCorrect, stats.NullTotal)
		}
	}
	summary := eval.Aggregate(cases)
	average := 0.0
	if summary.Documents > 0 {
		average = float64(summary.CostMicroUSD) / float64(summary.Documents) / 1_000_000
	}
	fmt.Fprintf(out, "\nescalation_rate=%.1f%% (%d/%d) total_cost_usd=%.6f average_cost_per_document_usd=%.6f p50_latency_ms=%d p95_latency_ms=%d\n", eval.Rate(summary.Escalated, summary.Documents), summary.Escalated, summary.Documents, float64(summary.CostMicroUSD)/1_000_000, average, eval.Percentile(summary.Latencies, 50), eval.Percentile(summary.Latencies, 95))
}
