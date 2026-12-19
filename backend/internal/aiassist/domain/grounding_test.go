package domain_test

import (
	"testing"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

func TestGroundingVerdictCanOnlyDowngrade(t *testing.T) {
	tests := []struct {
		name     string
		verdict  domain.AdviceVerdict
		activity domain.ActivityLink
		want     domain.AdviceVerdict
	}{
		{name: "related keeps rules verdict", verdict: domain.VerdictDeductible, activity: domain.ActivityRelated, want: domain.VerdictDeductible},
		{name: "unrelated downgrades deductible", verdict: domain.VerdictDeductible, activity: domain.ActivityUnrelated, want: domain.VerdictUncertain},
		{name: "unclear downgrades partial", verdict: domain.VerdictPartial, activity: domain.ActivityUnclear, want: domain.VerdictUncertain},
		{name: "not evaluated keeps not deductible", verdict: domain.VerdictNotDeductible, activity: domain.ActivityNotEvaluated, want: domain.VerdictNotDeductible},
		{name: "cannot upgrade uncertain", verdict: domain.VerdictUncertain, activity: domain.ActivityRelated, want: domain.VerdictUncertain},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := domain.ApplyActivityLink(tt.verdict, tt.activity); got != tt.want {
				t.Fatalf("ApplyActivityLink() = %q, want %q", got, tt.want)
			}
		})
	}
}

func TestNoBasisInForceDowngradesVerdict(t *testing.T) {
	for _, verdict := range []domain.AdviceVerdict{domain.VerdictDeductible, domain.VerdictPartial, domain.VerdictNotDeductible} {
		if got := domain.WithoutBasis(verdict, 0); got != domain.VerdictUncertain {
			t.Errorf("WithoutBasis(%q, 0) = %q, want incierto", verdict, got)
		}
	}
	if got := domain.WithoutBasis(domain.VerdictDeductible, 1); got != domain.VerdictDeductible {
		t.Errorf("With candidates = %q, want deducible", got)
	}
}

func TestGroundingCitationRequiresCandidateActiveResolutionAndHashMatch(t *testing.T) {
	citation := domain.GroundingCitation{ID: "LISR:27:I", ContentHash: "candidate-hash"}
	if !citation.ValidFor(true, true, "candidate-hash") {
		t.Fatal("matching candidate resolved in active version should be accepted")
	}
	for _, tc := range []struct {
		name      string
		candidate bool
		active    bool
		hash      string
	}{
		{name: "outside candidate set", candidate: false, active: true, hash: "candidate-hash"},
		{name: "not active", candidate: true, active: false, hash: "candidate-hash"},
		{name: "content changed", candidate: true, active: true, hash: "different-hash"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if citation.ValidFor(tc.candidate, tc.active, tc.hash) {
				t.Fatal("invalid selected passage must be rejected")
			}
		})
	}
}
