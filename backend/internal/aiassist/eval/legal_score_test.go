package eval

import (
	"testing"
)

func TestLegalScoringMetricsAndDraftGate(t *testing.T) {
	t.Run("recall at eight", func(t *testing.T) {
		if got := RecallAtK([]string{"a", "b", "c"}, []string{"c", "x", "a"}, 8); got != 2.0/3 {
			t.Fatalf("RecallAtK = %v, want 2/3", got)
		}
	})
	t.Run("top k hit", func(t *testing.T) {
		if !TopKHit([]string{"621", "622", "623"}, []string{"623"}, 3) {
			t.Fatal("expected top-3 hit")
		}
	})
	t.Run("Wilson interval", func(t *testing.T) {
		low, high := WilsonInterval(95, 100, 1.96)
		if low < 0.888 || low > 0.889 || high < 0.978 || high > 0.979 {
			t.Fatalf("Wilson interval = (%v, %v)", low, high)
		}
	})
	t.Run("draft labels never gate", func(t *testing.T) {
		if ThresholdMissed(0.5, 0.95, "draft", false) {
			t.Fatal("draft labels must not gate")
		}
		if ThresholdMissed(0.5, 0.95, "accepted", true) {
			t.Fatal("dry runs must not gate")
		}
		if !ThresholdMissed(0.5, 0.95, "accepted", false) {
			t.Fatal("accepted labels below threshold must gate")
		}
	})
	t.Run("metric report keeps counts interval and gate", func(t *testing.T) {
		report := ScoreLegalMetric(94, 100, 0.95, "accepted", false)
		if report.Numerator != 94 || report.Denominator != 100 || report.Rate != 0.94 || report.Passed || !report.Gated {
			t.Fatalf("accepted report = %#v", report)
		}
		draft := ScoreLegalMetric(20, 100, 0.95, "draft", false)
		if !draft.Passed || draft.Gated {
			t.Fatalf("draft report must remain non-gating: %#v", draft)
		}
	})
}

func TestLegalGoldenSetCaseCountsAndDraftLabels(t *testing.T) {
	sets := []struct {
		name string
		min  int
	}{
		{"legal-advice.jsonl", 60}, {"legal-activity.jsonl", 40},
		{"legal-out-of-scope.jsonl", 15}, {"legal-giro.jsonl", 50},
		{"legal-retrieval.jsonl", 60},
	}
	for _, set := range sets {
		t.Run(set.name, func(t *testing.T) {
			cases, err := LoadLegalCases("testdata/legal/" + set.name)
			if err != nil {
				t.Fatal(err)
			}
			if len(cases) < set.min {
				t.Fatalf("got %d cases, want at least %d", len(cases), set.min)
			}
			for _, c := range cases {
				if c.LabelStatus != "draft" || c.LabelledBy != "" {
					t.Fatalf("case %q must have explicitly unverified draft labels", c.ID)
				}
			}
		})
	}
}
