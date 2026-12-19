package domain_test

import (
	"testing"

	"github.com/romodevx/control-contable/backend/internal/legalcorpus/domain"
)

func TestCitationValidationRequiresCandidateActiveResolutionAndMatchingHash(t *testing.T) {
	tests := []struct {
		name       string
		candidate  bool
		active     bool
		storedHash string
		want       bool
	}{
		{name: "candidate resolves and hash matches", candidate: true, active: true, storedHash: "sha256:a", want: true},
		{name: "not a candidate", candidate: false, active: true, storedHash: "sha256:a"},
		{name: "does not resolve in active version", candidate: true, active: false, storedHash: "sha256:a"},
		{name: "content changed", candidate: true, active: true, storedHash: "sha256:b"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			citation, err := domain.NewCitation("LISR:27:I", "sha256:a")
			if err != nil {
				t.Fatal(err)
			}
			if got := citation.ValidFor(tt.candidate, tt.active, tt.storedHash); got != tt.want {
				t.Fatalf("ValidFor() = %v, want %v", got, tt.want)
			}
		})
	}
}
