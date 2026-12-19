package usecase

import (
	"errors"
	"math"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

// GroundedAdvicePromptVersion identifies the structured grounded-advice prompt contract.
const GroundedAdvicePromptVersion = "legal-grounded-advice-v1"

// ErrInvalidGroundedClassification reports a category outside the trusted rules catalog.
var ErrInvalidGroundedClassification = errors.New("aiassist: invalid grounded classification")

// ValidateGroundedClassification drops non-candidate passage IDs and rejects categories outside the rules catalog.
func ValidateGroundedClassification(result GroundedClassification, categories []string, passages []GroundingPassage) (GroundedClassification, error) {
	if !containsCode(categories, result.CategoryCode) {
		return GroundedClassification{}, ErrInvalidGroundedClassification
	}
	allowed := make(map[string]struct{}, len(passages))
	for _, passage := range passages {
		allowed[passage.ID] = struct{}{}
	}
	selected := make([]string, 0, len(result.PassageIDs))
	seen := make(map[string]struct{}, len(result.PassageIDs))
	for _, id := range result.PassageIDs {
		if _, candidate := allowed[id]; !candidate {
			continue
		}
		if _, duplicate := seen[id]; duplicate {
			continue
		}
		seen[id] = struct{}{}
		selected = append(selected, id)
	}
	result.PassageIDs = selected
	if math.IsNaN(result.Confidence) || math.IsInf(result.Confidence, 0) {
		result.Confidence = 0
	}
	result.Confidence = math.Max(0, math.Min(1, result.Confidence))
	if result.ActivityLink != domain.ActivityRelated && result.ActivityLink != domain.ActivityUnrelated && result.ActivityLink != domain.ActivityUnclear && result.ActivityLink != domain.ActivityNotEvaluated {
		result.ActivityLink = domain.ActivityUnclear
	}
	return result, nil
}
