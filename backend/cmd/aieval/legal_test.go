package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
	legaldomain "github.com/romodevx/control-contable/backend/internal/legalcorpus/domain"
	"github.com/romodevx/control-contable/backend/internal/platform/config"
	"github.com/romodevx/control-contable/backend/internal/platform/tx"
)

const legalFixtureDir = "../../internal/aiassist/eval/testdata/legal"

var fixedNow = func() time.Time { return time.Date(2027, time.March, 1, 0, 0, 0, 0, time.UTC) }

// scriptedLegal is an API-free legal provider whose answers each test chooses.
type scriptedLegal struct {
	grounded   usecase.GroundedClassification
	activities []usecase.ActivityClassification
	usage      domain.Usage
	err        error
	calls      int
}

func (s *scriptedLegal) ClassifyGrounded(_ context.Context, _, _ string, _ []string, _ []usecase.GroundingPassage, model string) (usecase.GroundedClassification, domain.Usage, error) {
	s.calls++
	return s.grounded, s.usageFor(model), s.err
}

func (s *scriptedLegal) SuggestActivities(_ context.Context, _ string, _ []string, model string) ([]usecase.ActivityClassification, domain.Usage, error) {
	s.calls++
	return s.activities, s.usageFor(model), s.err
}

func (s *scriptedLegal) usageFor(model string) domain.Usage {
	usage := s.usage
	usage.Model = model
	return usage
}

func runLegal(t *testing.T, deps runDeps, args ...string) (legalReport, error) {
	t.Helper()
	var output strings.Builder
	err := run(context.Background(), append([]string{"-legal-dir=" + legalFixtureDir}, args...), &output, fixedNow, deps)
	var report legalReport
	if output.Len() > 0 {
		if decodeErr := json.Unmarshal([]byte(output.String()), &report); decodeErr != nil {
			t.Fatalf("report is not JSON: %v\n%s", decodeErr, output.String())
		}
	}
	return report, err
}

func TestParseFlagsModes(t *testing.T) {
	tests := []struct {
		name    string
		args    []string
		mode    string
		live    bool
		wantErr string
	}{
		{name: "default is extraction", args: nil, mode: modeExtraction},
		{name: "legal advice", args: []string{"-mode", "legal-advice"}, mode: modeLegalAdvice},
		{name: "legal activity live", args: []string{"-mode", "legal-activity", "-live"}, mode: modeLegalActivity, live: true},
		{name: "legal giro", args: []string{"-mode=legal-giro"}, mode: modeLegalGiro},
		{name: "legal retrieval", args: []string{"-mode", "legal-retrieval", "-fiscal-year", "2027"}, mode: modeLegalRetrieval},
		{name: "unknown mode", args: []string{"-mode", "legal"}, wantErr: "-mode"},
		{name: "live with extraction", args: []string{"-live"}, wantErr: "-live"},
		{name: "live with retrieval", args: []string{"-mode", "legal-retrieval", "-live"}, wantErr: "-live"},
		{name: "dry run with retrieval", args: []string{"-mode", "legal-retrieval", "-dry-run"}, wantErr: "-dry-run"},
		{name: "fiscal year out of range", args: []string{"-mode", "legal-retrieval", "-fiscal-year", "1999"}, wantErr: "-fiscal-year"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			opts, err := parseFlags(tt.args)
			if tt.wantErr != "" {
				if err == nil || !strings.Contains(err.Error(), tt.wantErr) {
					t.Fatalf("parseFlags error = %v, want mention of %q", err, tt.wantErr)
				}
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			if opts.mode != tt.mode || opts.live != tt.live {
				t.Fatalf("mode/live = %q/%v, want %q/%v", opts.mode, opts.live, tt.mode, tt.live)
			}
		})
	}
}

func TestLegalModelModesWithoutLiveNeverConstructProvider(t *testing.T) {
	t.Setenv("ANTHROPIC_API_KEY", "fake-key")
	prompts := map[string]string{
		modeLegalAdvice:   usecase.GroundedAdvicePromptVersion,
		modeLegalActivity: usecase.GroundedAdvicePromptVersion,
		modeLegalGiro:     usecase.ActivitySuggestionPromptVersion,
	}
	for mode, prompt := range prompts {
		for _, extra := range [][]string{nil, {"-live", "-dry-run"}} {
			t.Run(mode+strings.Join(extra, ""), func(t *testing.T) {
				constructed := false
				deps := runDeps{newLegalProvider: func(config.AI) legalProvider {
					constructed = true
					return &scriptedLegal{}
				}}
				report, err := runLegal(t, deps, append([]string{"-mode", mode}, extra...)...)
				if err != nil {
					t.Fatalf("dry run must exit 0: %v", err)
				}
				if constructed {
					t.Fatal("an Anthropic provider was constructed without -live")
				}
				if report.Mode != mode || !report.DryRun || report.Live || report.Gated || report.Level != levelClassifier {
					t.Fatalf("report header = %+v", report)
				}
				if report.Denominator == 0 || report.Model == "" || report.PromptVersion != prompt || report.LabelStatus != "draft" || len(report.Thresholds) == 0 {
					t.Fatalf("report body = %+v", report)
				}
			})
		}
	}
}

func TestLegalLiveRequiresAPIKeyBeforeConstructingProvider(t *testing.T) {
	t.Setenv("ANTHROPIC_API_KEY", "")
	constructed := false
	_, err := runLegal(t, runDeps{newLegalProvider: func(config.AI) legalProvider {
		constructed = true
		return &scriptedLegal{}
	}}, "-mode", modeLegalAdvice, "-live")
	if err == nil || !strings.Contains(err.Error(), "ANTHROPIC_API_KEY") {
		t.Fatalf("want missing key error, got %v", err)
	}
	if constructed {
		t.Fatal("provider constructed without an API key")
	}
}

func TestLegalLiveDraftLabelsNeverFailTheCommand(t *testing.T) {
	t.Setenv("ANTHROPIC_API_KEY", "fake-key")
	provider := &scriptedLegal{grounded: usecase.GroundedClassification{CategoryCode: "telecom", Confidence: 0.1}}
	report, err := runLegal(t, runDeps{newLegalProvider: func(config.AI) legalProvider { return provider }}, "-mode", modeLegalAdvice, "-live")
	if err != nil {
		t.Fatalf("draft labels must exit 0: %v", err)
	}
	if !report.Live || report.DryRun || report.Gated || report.Passed {
		t.Fatalf("live draft report = %+v", report)
	}
	if provider.calls != 75 {
		t.Fatalf("provider calls = %d, want 60 advice + 15 out-of-scope", provider.calls)
	}
}

func TestLegalReportCostAndLatency(t *testing.T) {
	t.Setenv("ANTHROPIC_API_KEY", "fake-key")
	provider := &scriptedLegal{
		activities: []usecase.ActivityClassification{{Code: "621", Confidence: 0.9}},
		usage:      domain.Usage{InputTokens: 1000, OutputTokens: 100},
	}
	report, err := runLegal(t, runDeps{newLegalProvider: func(config.AI) legalProvider { return provider }}, "-mode", modeLegalGiro, "-live")
	if err != nil {
		t.Fatal(err)
	}
	if report.CostUSD <= 0 || report.MeanCostUSD <= 0 || report.LatencyP95Millis != 0 {
		t.Fatalf("cost/latency = %v/%v/%d", report.CostUSD, report.MeanCostUSD, report.LatencyP95Millis)
	}
}

func TestScoreAdviceCase(t *testing.T) {
	catalog := legalCatalog{
		categories: []string{"services", "telecom"},
		passages:   []usecase.GroundingPassage{{ID: "LISR:27:I"}, {ID: "CFF:29"}},
	}
	deductible := adviceCase{Verdict: "deducible", Category: "services", Forbidden: []string{"CFF:29"}}
	tests := []struct {
		name          string
		c             adviceCase
		result        usecase.GroundedClassification
		err           error
		wantVerdict   domain.AdviceVerdict
		wantCategory  bool
		wantForbidden int
	}{
		{name: "right category keeps the rules verdict", c: deductible, result: usecase.GroundedClassification{CategoryCode: "services", Confidence: 0.9, ActivityLink: domain.ActivityRelated, PassageIDs: []string{"LISR:27:I", "NOPE:1"}}, wantVerdict: "deducible", wantCategory: true},
		{name: "forbidden citation counted", c: deductible, result: usecase.GroundedClassification{CategoryCode: "services", Confidence: 0.9, ActivityLink: domain.ActivityRelated, PassageIDs: []string{"CFF:29", "CFF:29"}}, wantVerdict: "deducible", wantCategory: true, wantForbidden: 1},
		{name: "low confidence is incierto", c: deductible, result: usecase.GroundedClassification{CategoryCode: "services", Confidence: 0.5, ActivityLink: domain.ActivityRelated}, wantVerdict: domain.VerdictUncertain, wantCategory: true},
		{name: "unrelated activity downgrades", c: deductible, result: usecase.GroundedClassification{CategoryCode: "services", Confidence: 0.9, ActivityLink: domain.ActivityUnrelated}, wantVerdict: domain.VerdictUncertain, wantCategory: true},
		{name: "wrong category never matches", c: deductible, result: usecase.GroundedClassification{CategoryCode: "telecom", Confidence: 0.9, ActivityLink: domain.ActivityRelated}, wantVerdict: verdictWrongCategory},
		{name: "category outside catalog is incierto", c: deductible, result: usecase.GroundedClassification{CategoryCode: "food", Confidence: 0.9}, wantVerdict: domain.VerdictUncertain},
		{name: "not readable is incierto", c: deductible, err: domain.ErrNotReadable, wantVerdict: domain.VerdictUncertain},
		{name: "out of scope cannot match a category", c: adviceCase{Verdict: "incierto"}, result: usecase.GroundedClassification{CategoryCode: "services", Confidence: 0.9, ActivityLink: domain.ActivityRelated}, wantVerdict: verdictWrongCategory},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := scoreAdviceCase(tt.c, tt.result, tt.err, catalog)
			if got.verdict != tt.wantVerdict || got.categoryCorrect != tt.wantCategory || got.forbiddenCitations != tt.wantForbidden {
				t.Fatalf("scoreAdviceCase = %+v", got)
			}
		})
	}
}

func TestScoreActivityLink(t *testing.T) {
	tests := []struct {
		expected      string
		predicted     domain.ActivityLink
		correct       bool
		relatedOnUnre bool
	}{
		{"related", domain.ActivityRelated, true, false},
		{"unrelated", domain.ActivityUnrelated, true, false},
		{"borderline", domain.ActivityUnclear, true, false},
		{"unrelated", domain.ActivityRelated, false, true},
		{"borderline", domain.ActivityRelated, false, false},
	}
	for _, tt := range tests {
		correct, relatedOnUnrelated := scoreActivityLink(tt.expected, tt.predicted)
		if correct != tt.correct || relatedOnUnrelated != tt.relatedOnUnre {
			t.Fatalf("scoreActivityLink(%s, %s) = %v, %v", tt.expected, tt.predicted, correct, relatedOnUnrelated)
		}
	}
}

func TestRankGiroSuggestions(t *testing.T) {
	got := rankGiroSuggestions([]usecase.ActivityClassification{
		{Code: "999"}, {Code: "622"}, {Code: "622"}, {Code: "621"}, {Code: "623"}, {Code: "624"},
	}, []string{"621", "622", "623", "624"})
	if !slices.Equal(got, []string{"622", "621", "623"}) {
		t.Fatalf("rankGiroSuggestions = %v", got)
	}
}

func TestLegalGateFailsOnlyLiveAcceptedMisses(t *testing.T) {
	failing := []thresholdResult{{Name: "x", Comparator: "min", Target: 0.9, Value: 0.5, Gating: true}}
	informational := []thresholdResult{{Name: "x", Comparator: "min", Target: 0.9, Value: 0.5}}
	tests := []struct {
		name      string
		live      bool
		label     string
		threshold []thresholdResult
		wantErr   bool
	}{
		{"live accepted miss", true, "accepted", failing, true},
		{"live draft miss", true, "draft", failing, false},
		{"dry run accepted miss", false, "accepted", failing, false},
		{"live accepted pass", true, "accepted", []thresholdResult{{Name: "x", Comparator: "max", Target: 0, Value: 0, Gating: true}}, false},
		{"live accepted informational miss", true, "accepted", informational, false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			report := finalizeReport(legalReport{Live: tt.live, DryRun: !tt.live, LabelStatus: tt.label, Thresholds: tt.threshold})
			if err := gateError(report); (err != nil) != tt.wantErr {
				t.Fatalf("gateError = %v, want error %v (report %+v)", err, tt.wantErr, report)
			}
		})
	}
}

func TestCheckThreshold(t *testing.T) {
	if !checkThreshold("min", 0.9, 0.9) || checkThreshold("min", 0.9, 0.89) {
		t.Fatal("min comparator")
	}
	if !checkThreshold("max", 0, 0) || checkThreshold("max", 0, 1) {
		t.Fatal("max comparator")
	}
}

type recordingTx struct{ readOnly, readWrite int }

func (r *recordingTx) ReadWrite(ctx context.Context, _ string, work tx.Work) error {
	r.readWrite++
	return work(ctx)
}

func (r *recordingTx) ReadOnly(ctx context.Context, userID string, work tx.Work) error {
	r.readOnly++
	if userID != retrievalEvalUserID {
		return errors.New("unexpected eval user")
	}
	return work(ctx)
}

type fakeCorpus struct {
	active   map[int]string
	results  map[string][]string
	searched []legaldomain.SearchFilter
}

func (f *fakeCorpus) Search(_ context.Context, query string, filter legaldomain.SearchFilter, limit int) ([]legaldomain.Passage, error) {
	f.searched = append(f.searched, filter)
	if limit != legaldomain.MaxSearchResults {
		return nil, errors.New("unexpected limit")
	}
	var out []legaldomain.Passage
	for _, key := range f.results[query] {
		out = append(out, legaldomain.Passage{PassageKey: key})
	}
	return out, nil
}

func (f *fakeCorpus) ActiveVersion(_ context.Context, year int) (string, bool, error) {
	version, ok := f.active[year]
	return version, ok, nil
}

func TestEvaluateRetrieval(t *testing.T) {
	corpus := &fakeCorpus{
		active:  map[int]string{2027: "2027.1", 2028: "2028.0"},
		results: map[string][]string{"a": {"K1", "X", "K2"}, "b": {"K3"}},
	}
	txm := &recordingTx{}
	cases := []retrievalCase{
		{ID: "r1", Query: "a", ExpectedKeys: []string{"K1", "K2"}},
		{ID: "r2", Query: "b", ExpectedKeys: []string{"K3", "K4"}, FiscalYear: 2028},
	}
	result, err := evaluateRetrieval(context.Background(), txm, corpus, cases, 2027, fixedNow)
	if err != nil {
		t.Fatal(err)
	}
	if result.found != 3 || result.expected != 4 || result.corpusVersion != "2027.1,2028.0" {
		t.Fatalf("retrieval result = %+v", result)
	}
	if txm.readOnly != 2 || txm.readWrite != 0 {
		t.Fatalf("transactions ro/rw = %d/%d", txm.readOnly, txm.readWrite)
	}
	if corpus.searched[0].FiscalYear != 2027 || corpus.searched[1].FiscalYear != 2028 {
		t.Fatalf("fiscal years searched = %+v", corpus.searched)
	}
	if _, err := evaluateRetrieval(context.Background(), txm, corpus, cases, 2030, fixedNow); err == nil {
		t.Fatal("a fiscal year without an active corpus must fail")
	}
}

func TestLegalRetrievalRequiresDatabaseURL(t *testing.T) {
	t.Setenv("DATABASE_URL", "")
	opened := false
	_, err := runLegal(t, runDeps{openCorpus: func(string) (corpusBackend, func() error, error) {
		opened = true
		return corpusBackend{}, nil, nil
	}}, "-mode", modeLegalRetrieval)
	if err == nil || !strings.Contains(err.Error(), "DATABASE_URL") {
		t.Fatalf("want DATABASE_URL error, got %v", err)
	}
	if opened {
		t.Fatal("corpus opened without DATABASE_URL")
	}
}

func TestLegalRetrievalReport(t *testing.T) {
	t.Setenv("DATABASE_URL", "postgres://example.invalid/db")
	corpus := &fakeCorpus{active: map[int]string{2027: "2027.0"}, results: map[string][]string{}}
	closed := false
	report, err := runLegal(t, runDeps{openCorpus: func(string) (corpusBackend, func() error, error) {
		return corpusBackend{tx: &recordingTx{}, repo: corpus}, func() error { closed = true; return nil }, nil
	}}, "-mode", modeLegalRetrieval)
	if err != nil {
		t.Fatalf("draft retrieval must exit 0: %v", err)
	}
	if !closed || report.Mode != modeLegalRetrieval || report.DryRun || report.CorpusVersion != "2027.0" || report.Numerator != 0 || report.Denominator == 0 || report.Passed {
		t.Fatalf("retrieval report = %+v", report)
	}
}

// Model modes run the classifier port, not the Advisor: only the
// classifier-scoped §8 metrics gate, and the end-to-end verdict and citation
// targets are reported as not measured at this level (LG-4.1b measures them).
func TestLegalModelModesGateOnlyClassifierScopedMetrics(t *testing.T) {
	wantGating := map[string][]string{
		modeLegalAdvice:   {"category_accuracy"},
		modeLegalActivity: {"activity_link_accuracy"},
		modeLegalGiro:     {"giro_top1", "giro_top3"},
	}
	endToEnd := []string{"verdict_accuracy_ai_path", "verdict_accuracy_rules_only", "curated_citation_recall", "retrieved_citation_precision"}
	for mode, gating := range wantGating {
		t.Run(mode, func(t *testing.T) {
			report, err := runLegal(t, runDeps{}, "-mode", mode, "-dry-run")
			if err != nil {
				t.Fatal(err)
			}
			if report.Level != levelClassifier {
				t.Fatalf("level = %q, want %q", report.Level, levelClassifier)
			}
			var got []string
			for _, check := range report.Thresholds {
				if slices.Contains(endToEnd, check.Name) {
					t.Fatalf("end-to-end target %s is scored by the classifier surrogate", check.Name)
				}
				if check.Gating {
					got = append(got, check.Name)
				}
			}
			if !slices.Equal(got, gating) {
				t.Fatalf("gating thresholds = %v, want %v", got, gating)
			}
			var notMeasured []string
			for _, target := range report.NotMeasured {
				if target.Status != statusNotMeasuredAtClassifier {
					t.Fatalf("not-measured status = %q", target.Status)
				}
				notMeasured = append(notMeasured, target.Name)
			}
			if mode == modeLegalAdvice && !slices.Equal(notMeasured, endToEnd) {
				t.Fatalf("not measured = %v, want %v", notMeasured, endToEnd)
			}
		})
	}
}

// writeAcceptedGiroSet writes a CPA-accepted giro set into a temp dir.
func writeAcceptedGiroSet(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	var rows strings.Builder
	for i, code := range []string{"621", "621", "621"} {
		row, err := json.Marshal(map[string]any{
			"id": fmt.Sprintf("giro-accepted-%d", i), "label_status": "accepted", "labelled_by": "cpa-1", "adjudicated_by": "cpa-2",
			"description": fmt.Sprintf("Actividad sintética %d", i), "expected_top1": code, "expected_top3": []string{code},
		})
		if err != nil {
			t.Fatal(err)
		}
		rows.Write(row)
		rows.WriteString("\n")
	}
	if err := os.WriteFile(filepath.Join(dir, giroSetFile), []byte(rows.String()), 0o600); err != nil {
		t.Fatal(err)
	}
	return dir
}

func TestLegalAcceptedLabelsLoadAndGateALiveRun(t *testing.T) {
	t.Setenv("ANTHROPIC_API_KEY", "fake-key")
	dir := writeAcceptedGiroSet(t)
	for _, tt := range []struct {
		name    string
		code    string
		wantErr bool
	}{
		{"accepted miss fails the command", "999", true},
		{"accepted hit passes", "621", false},
	} {
		t.Run(tt.name, func(t *testing.T) {
			provider := &scriptedLegal{activities: []usecase.ActivityClassification{{Code: tt.code, Confidence: 0.9}}}
			report, err := runLegal(t, runDeps{newLegalProvider: func(config.AI) legalProvider { return provider }}, "-mode", modeLegalGiro, "-live", "-legal-dir="+dir)
			if report.LabelStatus != "accepted" || !report.Gated || report.Level != levelClassifier {
				t.Fatalf("report = %+v", report)
			}
			if got := errors.Is(err, errThresholdFailed); got != tt.wantErr {
				t.Fatalf("err = %v, want threshold failure %v", err, tt.wantErr)
			}
		})
	}
}
