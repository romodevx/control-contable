package usecase_test

import (
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
	"github.com/romodevx/control-contable/backend/internal/aiassist/usecase"
)

func TestValidateGroundedClassificationDropsNonCandidateIDs(t *testing.T) {
	require.Equal(t, "legal-grounded-advice-v1", usecase.GroundedAdvicePromptVersion)
	got, err := usecase.ValidateGroundedClassification(usecase.GroundedClassification{
		CategoryCode: "services", Confidence: 1.4, ActivityLink: domain.ActivityRelated,
		PassageIDs: []string{"LISR:27:I", "RMF:untrusted", "LISR:27:I"},
	}, []string{"services"}, []usecase.GroundingPassage{{ID: "LISR:27:I"}})
	require.NoError(t, err)
	require.Equal(t, []string{"LISR:27:I"}, got.PassageIDs)
	require.Equal(t, 1.0, got.Confidence)
}

func TestValidateGroundedClassificationRejectsCategoryOutsideRules(t *testing.T) {
	_, err := usecase.ValidateGroundedClassification(usecase.GroundedClassification{CategoryCode: "unknown"}, []string{"services"}, nil)
	require.ErrorIs(t, err, usecase.ErrInvalidGroundedClassification)
}
