package usecase_test

import (
	"context"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/aiassist/aiassisttest"
	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
)

type groundedFixtures struct {
	enabled    bool
	rules      *ruleRefsFake
	search     *passagesFake
	activity   activityFake
	classifier *aiassisttest.GroundedClassifier
	events     []string
}

func groundedAdviceFixtures(t *testing.T) *groundedFixtures {
	t.Helper()
	fixtures := &groundedFixtures{enabled: true, rules: &ruleRefsFake{}, search: &passagesFake{rows: map[string]usecase.LegalPassage{}}, activity: activityFake{label: "Consultoría", ok: true}, classifier: &aiassisttest.GroundedClassifier{Result: aiassisttest.GroundedResponse{CategoryCode: "services", Confidence: .9, ActivityLink: domain.ActivityRelated}}}
	fixtures.rules.events = &fixtures.events
	fixtures.search.events = &fixtures.events
	fixtures.activity.events = &fixtures.events
	fixtures.search.version = "2026.1"
	fixtures.search.rows["LISR:27:I"] = usecase.LegalPassage{ID: "LISR:27:I", Text: "Texto LISR oficial", ContentHash: "hash-lisr", Document: "LISR", Reference: "Artículo 27, fracción I", OfficialURL: "https://example.test/lisr", Version: "2026.1", PublishedOn: time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)}
	return fixtures
}

func newGroundedAdvisor(t *testing.T, base extractionTestDeps, rules *adviceRulesFake, legacy *aiassisttest.Classifier, grounding *groundedFixtures) *usecase.Advisor {
	t.Helper()
	service, err := usecase.NewAdvisor(usecase.AdvisorDependencies{
		Tx: base.Tx, Rules: rules, Consent: base.Consent, Idempotency: base.Idempotency, Limiter: base.Limiter,
		Quota: base.Quota, Classifier: legacy, GroundedClassifier: grounding.classifier,
		GroundingFlag: grounding, Activity: grounding.activity, RuleRefs: grounding.rules, Passages: grounding.search,
		Model: "claude-haiku-5-5", Prices: domain.PriceTable{"claude-haiku-5-5": {Input: 1}}, Clock: base.Clock, Logger: base.Logger,
	})
	require.NoError(t, err)
	return service
}

func (f *groundedFixtures) Enabled(context.Context, string) bool { return f.enabled }

type ruleRefsFake struct {
	refs   []string
	err    error
	events *[]string
}

func (f *ruleRefsFake) Refs(_ context.Context, _, _ string, _ int) ([]string, error) {
	if f.events != nil {
		*f.events = append(*f.events, "refs")
	}
	return append([]string(nil), f.refs...), f.err
}

type passagesFake struct {
	results []usecase.LegalPassage
	rows    map[string]usecase.LegalPassage
	version string
	err     error
	calls   []string
	events  *[]string
}

func (f *passagesFake) Search(_ context.Context, query string, year, limit int) ([]usecase.LegalPassage, error) {
	f.calls = append(f.calls, query)
	if f.events != nil {
		*f.events = append(*f.events, "search")
	}
	return append([]usecase.LegalPassage(nil), f.results...), f.err
}

func (f *passagesFake) LookupByKey(_ context.Context, _ int, key string) (usecase.LegalPassage, bool, error) {
	if f.events != nil {
		*f.events = append(*f.events, "lookup:"+key)
	}
	passage, ok := f.rows[key]
	if !ok {
		for _, candidate := range f.results {
			if candidate.ID == key {
				passage, ok = candidate, true
				break
			}
		}
	}
	return passage, ok, f.err
}

func (f *passagesFake) ActiveVersion(context.Context, int) (string, bool, error) {
	if f.events != nil {
		*f.events = append(*f.events, "active-version")
	}
	return f.version, f.version != "", f.err
}

type activityFake struct {
	label  string
	code   string
	ok     bool
	err    error
	events *[]string
}

func (f activityFake) Activity(context.Context, string, string) (string, string, bool, error) {
	if f.events != nil {
		*f.events = append(*f.events, "giro")
	}
	return f.label, f.code, f.ok, f.err
}

func citationIDs(citations []domain.LegalCitation) []string {
	ids := make([]string, 0, len(citations))
	for _, citation := range citations {
		ids = append(ids, citation.ID)
	}
	return ids
}

func citationOrigins(citations []domain.LegalCitation) []string {
	origins := make([]string, 0, len(citations))
	for _, citation := range citations {
		origins = append(origins, citation.Origin)
	}
	return origins
}
