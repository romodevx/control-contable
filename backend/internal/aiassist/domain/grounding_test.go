package domain_test

import (
	"testing"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

func TestGroundingVerdictCanOnlyDowngrade(t *testing.T) {
	verdicts := []domain.AdviceVerdict{domain.VerdictDeductible, domain.VerdictPartial, domain.VerdictNotDeductible, domain.VerdictUncertain}
	activities := []domain.ActivityLink{domain.ActivityRelated, domain.ActivityUnrelated, domain.ActivityUnclear, domain.ActivityNotEvaluated}
	for _, verdict := range verdicts {
		for _, activity := range activities {
			for _, hasBasis := range []bool{true, false} {
				name := string(verdict) + "/" + string(activity) + "/basis=" + map[bool]string{true: "yes", false: "no"}[hasBasis]
				t.Run(name, func(t *testing.T) {
					got := domain.ApplyActivityLink(verdict, activity)
					want := verdict
					if (verdict == domain.VerdictDeductible || verdict == domain.VerdictPartial) && (activity == domain.ActivityUnrelated || activity == domain.ActivityUnclear) {
						want = domain.VerdictUncertain
					}
					if got != want {
						t.Fatalf("ApplyActivityLink() = %q, want %q", got, want)
					}
					basisCount := 1
					if !hasBasis {
						basisCount = 0
					}
					got = domain.WithoutBasis(got, basisCount)
					if !hasBasis && (want == domain.VerdictDeductible || want == domain.VerdictPartial) {
						want = domain.VerdictUncertain
					}
					if got != want {
						t.Fatalf("WithoutBasis() = %q, want %q", got, want)
					}
				})
			}
		}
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
