package usecase

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"strings"

	"github.com/romodevx/control-contable/backend/internal/aiassist/domain"
)

const (
	groundingCandidateLimit = 8
	groundingCitationLimit  = 6
	maxCitationExcerptRunes = 600
	noLegalBasisReason      = "Fundamento legal pendiente de actualizar. No estoy seguro de si este gasto es deducible."
	activityUnclearReason   = "Verifica que este gasto sea estrictamente indispensable para tu actividad."
)

type citationOrigin string

const (
	citationOriginRule      citationOrigin = "rule"
	citationOriginRetrieved citationOrigin = "retrieved"
)

func (a *Advisor) groundingEnabled(ctx context.Context) bool {
	return a.deps.GroundingFlag != nil && a.deps.GroundingFlag.Enabled(ctx, "module_legalgrounding")
}

func (a *Advisor) groundedRulesOnly(ctx context.Context, request AdviceRequest) (AdviceResult, error) {
	if a.deps.RuleRefs == nil || a.deps.Passages == nil {
		return AdviceResult{}, ErrMissingAdviceDependency
	}
	facts, err := a.deps.Rules.Facts(ctx, adviceFactsInput(request, *request.CategoryCode))
	if err != nil {
		return AdviceResult{}, err
	}
	year := request.PaidOn.Year()
	refs, passages, corpusVersion, err := a.curatedCitations(ctx, request, *request.CategoryCode, year)
	if err != nil {
		return AdviceResult{}, err
	}
	advice := domain.Advise(facts)
	activity := domain.ActivityNotEvaluated
	advice.ActivityLink = &activity
	advice.Citations = capCitations(refs)
	setCorpusVersion(&advice, passages)
	if advice.CorpusVersion == nil && corpusVersion != "" {
		advice.CorpusVersion = &corpusVersion
	}
	a.applyBasis(&advice)
	a.logGroundingMetrics(advice, "rules")
	quota, err := a.adviceQuota(ctx, request.UserID)
	if err != nil {
		return AdviceResult{}, err
	}
	category := *request.CategoryCode
	return AdviceResult{Advice: advice, Source: "rules", SuggestedCategoryCode: &category, Quota: quota}, nil
}

func (a *Advisor) groundedAI(ctx context.Context, request AdviceRequest, categories []string) (AdviceResult, error) {
	if a.deps.GroundedClassifier == nil || a.deps.Activity == nil || a.deps.RuleRefs == nil || a.deps.Passages == nil {
		return AdviceResult{}, ErrMissingAdviceDependency
	}
	if err := a.requireConsent(ctx, request.UserID); err != nil {
		return AdviceResult{}, err
	}
	release, err := a.deps.Limiter.Acquire(request.UserID)
	if err != nil {
		return AdviceResult{}, err
	}
	defer release()
	if err := a.claim(ctx, request); err != nil {
		return AdviceResult{}, err
	}
	answered := false
	defer func() {
		if !answered {
			a.releaseClaim(ctx, request)
		}
	}()
	year := request.PaidOn.Year()
	activity, candidates, corpusVersion, err := a.groundingInputs(ctx, request, year)
	if err != nil {
		return AdviceResult{}, err
	}
	grounding := make([]GroundingPassage, 0, len(candidates))
	for _, passage := range candidates {
		grounding = append(grounding, GroundingPassage{ID: passage.ID, Text: passage.Text, ContentHash: passage.ContentHash})
	}
	var classification GroundedClassification
	_, err = a.deps.Quota.Run(ctx, request.UserID, domain.KindAdvice, request.RequestID, func(callCtx context.Context) (ProviderResult, error) {
		result, usage, callErr := a.deps.GroundedClassifier.ClassifyGrounded(callCtx, request.Description, activity, categories, grounding, a.deps.Model)
		call := CallRecord{Usage: usage, PromptVersion: GroundedAdvicePromptVersion, CorpusVersion: corpusVersion, Outcome: domain.OutcomeOK, CostMicroUSD: domain.CostMicroUSD(usage, a.deps.Prices)}
		if errors.Is(callErr, domain.ErrNotReadable) || (callErr == nil && !containsCode(categories, result.CategoryCode)) {
			call.Outcome = domain.OutcomeNotReadable
			return ProviderResult{Outcome: domain.OutcomeNotReadable, Calls: []CallRecord{call}}, nil
		}
		if callErr != nil {
			call.Outcome = providerOutcome(callErr)
			return ProviderResult{Outcome: call.Outcome, Calls: []CallRecord{call}}, mapAdviceProviderError(callErr, a.deps.Logger, request.RequestID)
		}
		classification, err = ValidateGroundedClassification(result, categories, grounding)
		if err != nil {
			call.Outcome = domain.OutcomeNotReadable
			return ProviderResult{Outcome: domain.OutcomeNotReadable, Calls: []CallRecord{call}}, nil
		}
		return ProviderResult{Outcome: domain.OutcomeOK, Usage: usage, Calls: []CallRecord{call}}, nil
	})
	if err != nil {
		return AdviceResult{}, err
	}
	answered = true
	resultCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), postCallReadTimeout)
	defer cancel()
	if classification.CategoryCode == "" || !containsCode(categories, classification.CategoryCode) {
		return a.uncertainResult(resultCtx, request.UserID)
	}
	facts, err := a.deps.Rules.Facts(resultCtx, adviceFactsInput(request, classification.CategoryCode))
	if err != nil {
		if errors.Is(err, ErrAdviceCategoryUnknown) {
			return a.uncertainResult(resultCtx, request.UserID)
		}
		return AdviceResult{}, err
	}
	facts.Classified = &domain.Classification{Confidence: classification.Confidence}
	quota, err := a.adviceQuota(resultCtx, request.UserID)
	if err != nil {
		return AdviceResult{}, err
	}
	advice := domain.Advise(facts)
	refs, refPassages, _, err := a.curatedCitations(resultCtx, request, classification.CategoryCode, year)
	if err != nil {
		return AdviceResult{}, err
	}
	retrieved, retrievedPassages, err := a.selectedCitations(resultCtx, request.UserID, year, classification.PassageIDs, candidates)
	if err != nil {
		return AdviceResult{}, err
	}
	all := make([]domain.LegalCitation, 0, len(refs)+len(retrieved))
	all = append(all, refs...)
	all = append(all, retrieved...)
	advice.Citations = capCitations(all)
	versions := make([]LegalPassage, 0, len(refPassages)+len(retrievedPassages))
	versions = append(versions, refPassages...)
	versions = append(versions, retrievedPassages...)
	setCorpusVersion(&advice, versions)
	if advice.CorpusVersion == nil && corpusVersion != "" {
		advice.CorpusVersion = &corpusVersion
	}
	link := classification.ActivityLink
	advice.ActivityLink = &link
	priorVerdict := advice.Verdict
	advice.Verdict = domain.ApplyActivityLink(priorVerdict, classification.ActivityLink)
	if advice.Verdict != priorVerdict {
		advice.Reasons = append(advice.Reasons, activityUnclearReason)
	}
	a.applyBasis(&advice)
	a.logGroundingMetrics(advice, "rules_ai")
	result := AdviceResult{Advice: advice, Source: "rules_ai", Quota: quota}
	if advice.Verdict != domain.VerdictUncertain {
		category := classification.CategoryCode
		result.SuggestedCategoryCode = &category
	}
	return result, nil
}

// logGroundingMetrics records only aggregate legal-grounding metadata; request
// descriptions, activity labels, and passage text never enter operational logs.
func (a *Advisor) logGroundingMetrics(advice domain.Advice, source string) {
	if a.deps.Logger == nil {
		return
	}
	corpusVersion := ""
	if advice.CorpusVersion != nil {
		corpusVersion = *advice.CorpusVersion
	}
	hasLegalBasis := false
	for _, citation := range advice.Citations {
		if citation.Origin == string(citationOriginRule) {
			hasLegalBasis = true
			break
		}
	}
	a.deps.Logger.Info("legal grounding advice completed",
		slog.String("event", "ai_legal_advice_completed"),
		slog.String("source", source),
		slog.String("corpus_version", corpusVersion),
		slog.Int("citation_count", len(advice.Citations)),
		slog.Bool("has_legal_basis", hasLegalBasis),
		slog.String("verdict", string(advice.Verdict)))
}

func (a *Advisor) groundingInputs(ctx context.Context, request AdviceRequest, year int) (string, []LegalPassage, string, error) {
	var activity string
	var candidates []LegalPassage
	var corpusVersion string
	err := a.deps.Tx.ReadOnly(ctx, request.UserID, func(readCtx context.Context) error {
		label, _, ok, err := a.deps.Activity.Activity(readCtx, request.UserID, request.TaxpayerID)
		if err != nil {
			return fmt.Errorf("aiassist: read taxpayer activity: %w", err)
		}
		if ok {
			activity = label
		}
		version, active, err := a.deps.Passages.ActiveVersion(readCtx, year)
		if err != nil {
			return fmt.Errorf("aiassist: read active corpus version: %w", err)
		}
		if active {
			corpusVersion = version
		}
		query := strings.TrimSpace(request.Description + " " + activity)
		candidates, err = a.deps.Passages.Search(readCtx, query, year, groundingCandidateLimit)
		if err != nil {
			return fmt.Errorf("aiassist: search legal passages: %w", err)
		}
		return nil
	})
	return activity, candidates, corpusVersion, err
}

func (a *Advisor) curatedCitations(ctx context.Context, request AdviceRequest, category string, year int) ([]domain.LegalCitation, []LegalPassage, string, error) {
	var citations []domain.LegalCitation
	var passages []LegalPassage
	var corpusVersion string
	err := a.deps.Tx.ReadOnly(ctx, request.UserID, func(readCtx context.Context) error {
		version, active, err := a.deps.Passages.ActiveVersion(readCtx, year)
		if err != nil {
			return fmt.Errorf("aiassist: read active corpus version: %w", err)
		}
		if active {
			corpusVersion = version
		}
		keys, err := a.deps.RuleRefs.Refs(readCtx, category, string(request.Regime), year)
		if err != nil {
			return fmt.Errorf("aiassist: read curated legal refs: %w", err)
		}
		for _, key := range keys {
			passage, ok, err := a.deps.Passages.LookupByKey(readCtx, year, key)
			if err != nil {
				return fmt.Errorf("aiassist: resolve curated legal ref: %w", err)
			}
			if !ok {
				continue
			}
			citations = append(citations, renderCitation(passage, citationOriginRule))
			passages = append(passages, passage)
		}
		return nil
	})
	return citations, passages, corpusVersion, err
}

func (a *Advisor) selectedCitations(ctx context.Context, userID string, year int, ids []string, candidates []LegalPassage) ([]domain.LegalCitation, []LegalPassage, error) {
	allowed := make(map[string]LegalPassage, len(candidates))
	for _, candidate := range candidates {
		allowed[candidate.ID] = candidate
	}
	var citations []domain.LegalCitation
	var passages []LegalPassage
	err := a.deps.Tx.ReadOnly(ctx, userID, func(readCtx context.Context) error {
		for _, id := range ids {
			candidate, found := allowed[id]
			if !found {
				continue
			}
			passage, ok, err := a.deps.Passages.LookupByKey(readCtx, year, id)
			if err != nil {
				return fmt.Errorf("aiassist: resolve selected legal passage: %w", err)
			}
			citation := domain.GroundingCitation{ID: id, ContentHash: candidate.ContentHash}
			if !citation.ValidFor(true, ok, passage.ContentHash) {
				continue
			}
			citations = append(citations, renderCitation(passage, citationOriginRetrieved))
			passages = append(passages, passage)
		}
		return nil
	})
	return citations, passages, err
}

func renderCitation(passage LegalPassage, origin citationOrigin) domain.LegalCitation {
	excerpt := passage.Text
	if len([]rune(excerpt)) > maxCitationExcerptRunes {
		excerpt = string([]rune(excerpt)[:maxCitationExcerptRunes])
	}
	return domain.LegalCitation{ID: passage.ID, Document: passage.Document, Reference: passage.Reference, Excerpt: excerpt,
		OfficialURL: passage.OfficialURL, PublishedOn: passage.PublishedOn, Origin: string(origin)}
}

func capCitations(citations []domain.LegalCitation) []domain.LegalCitation {
	seen := make(map[string]struct{}, len(citations))
	out := make([]domain.LegalCitation, 0, min(len(citations), groundingCitationLimit))
	for _, citation := range citations {
		if _, exists := seen[citation.ID]; exists {
			continue
		}
		seen[citation.ID] = struct{}{}
		out = append(out, citation)
		if len(out) == groundingCitationLimit {
			break
		}
	}
	return out
}

func setCorpusVersion(advice *domain.Advice, passages []LegalPassage) {
	for _, passage := range passages {
		if passage.Version != "" {
			version := passage.Version
			advice.CorpusVersion = &version
			return
		}
	}
}

func (a *Advisor) applyBasis(advice *domain.Advice) {
	curatedCount := 0
	for _, citation := range advice.Citations {
		if citation.Origin == string(citationOriginRule) {
			curatedCount++
		}
	}
	priorVerdict := advice.Verdict
	if domain.WithoutBasis(priorVerdict, curatedCount) != priorVerdict {
		advice.Verdict = domain.VerdictUncertain
		advice.Reasons = append(advice.Reasons, noLegalBasisReason)
	}
}
