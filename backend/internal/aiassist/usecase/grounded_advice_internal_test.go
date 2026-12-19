package usecase

import (
	"fmt"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

func TestCapCitationsDeduplicatesCuratedBeforeApplyingCap(t *testing.T) {
	citations := make([]domain.LegalCitation, 0, 8)
	citations = append(citations, domain.LegalCitation{ID: "same", Origin: "rule"}, domain.LegalCitation{ID: "same", Origin: "retrieved"})
	for i := 0; i < 7; i++ {
		citations = append(citations, domain.LegalCitation{ID: fmt.Sprintf("citation-%d", i), Origin: "retrieved"})
	}
	got := capCitations(citations)
	require.Len(t, got, 6)
	require.Equal(t, "rule", got[0].Origin)
	ids := make([]string, 0, len(got))
	for _, citation := range got {
		ids = append(ids, citation.ID)
	}
	require.Equal(t, []string{"same", "citation-0", "citation-1", "citation-2", "citation-3", "citation-4"}, ids)
}
