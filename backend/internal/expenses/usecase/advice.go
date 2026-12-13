package usecase

import (
	"context"
	"errors"

	"github.com/romodevx/control-contable/backend/internal/expenses/domain"
	"github.com/romodevx/control-contable/backend/internal/kernel/fiscal"
)

// AdviceFacts resolves the catalog and tax facts needed for deductibility
// advice. It is a read-only query, available for archived taxpayers and
// read-only users.
func (u *Expenses) AdviceFacts(ctx context.Context, in AdviceFactsInput) (AdviceFacts, error) {
	var vs fiscal.Violations
	fiscal.CheckEnum(&vs, domain.FieldPaymentMethod, in.PaymentMethod)
	if len(vs) > 0 {
		return AdviceFacts{}, present("read expense advice facts", violationsError(vs))
	}
	var out AdviceFacts
	err := u.deps.Tx.ReadOnly(ctx, in.UserID, func(ctx context.Context) error {
		profile, dated, hold, err := u.adviceContext(ctx, AdviceContextInput{UserID: in.UserID, TaxpayerID: in.TaxpayerID, Regime: in.Regime, PaidOn: in.PaidOn})
		if err != nil {
			return err
		}
		entry, err := u.deps.Categories.Rule(ctx, in.Regime, profile.PersonType, in.Category)
		if errors.Is(err, ErrCategoryNotFound) {
			return invalidField(domain.FieldCategoryCode, domain.ErrUnknownCategory)
		}
		if err != nil {
			return err
		}
		payer := profile.payer(hold)
		hint := domain.ResolveDeductibility(entry.Rule, payer)
		cashOver := domain.CashOverLimit(in.PaymentMethod, in.TotalPaid, int64(dated.CashPaymentLimit), entry.Rule.ElectronicPaymentOnly)
		// effectiveDeductible without a user override: advice is about the
		// category default (MODULE-expenses §2.4); keep the two in step.
		effectiveDefault := hint.DefaultDeductible && in.HasCFDI && !cashOver
		draft := domain.Draft{HasCFDI: in.HasCFDI}
		out = AdviceFacts{
			Category: in.Category, CategoryName: entry.Name, Note: entry.Note, LegalBasis: entry.LegalBasis,
			Hint: hint, CashOverLimit: cashOver, ElectronicPaymentOnly: entry.Rule.ElectronicPaymentOnly,
			IVACreditable: domain.IsCreditable(draft, payer, entry.Rule, effectiveDefault, cashOver),
			RESICOPF:      payer.Regime == fiscal.RegimeRESICO && payer.PersonType == fiscal.PersonFisica,
			Legend:        domain.Legend, CashLimitCents: int64(dated.CashPaymentLimit),
		}
		return nil
	})
	if err != nil {
		return AdviceFacts{}, present("read expense advice facts", err)
	}
	return out, nil
}

// AdviceCategories validates the dated taxpayer context and returns categories
// with rules for the requested regime and person type, in catalog order.
func (u *Expenses) AdviceCategories(ctx context.Context, in AdviceContextInput) ([]domain.CategoryCode, error) {
	var codes []domain.CategoryCode
	err := u.deps.Tx.ReadOnly(ctx, in.UserID, func(ctx context.Context) error {
		profile, _, _, err := u.adviceContext(ctx, in)
		if err != nil {
			return err
		}
		entries, err := u.deps.Categories.Rules(ctx, in.Regime, profile.PersonType)
		if err != nil {
			return err
		}
		codes = make([]domain.CategoryCode, 0, len(entries))
		for _, entry := range entries {
			codes = append(codes, entry.Rule.Category)
		}
		return nil
	})
	if err != nil {
		return nil, present("read expense advice categories", err)
	}
	return codes, nil
}

func (u *Expenses) adviceContext(ctx context.Context, in AdviceContextInput) (TaxpayerProfile, DatedParameters, RegimeHold, error) {
	_, profile, err := u.profile(ctx, in.UserID, in.TaxpayerID)
	if err != nil {
		return TaxpayerProfile{}, DatedParameters{}, RegimeHold{}, err
	}
	today, err := u.today()
	if err != nil {
		return TaxpayerProfile{}, DatedParameters{}, RegimeHold{}, err
	}
	if in.PaidOn.IsZero() || in.PaidOn.Before(fiscal.MinRecordDate) || in.PaidOn.After(today) {
		return TaxpayerProfile{}, DatedParameters{}, RegimeHold{}, invalidField(domain.FieldPaidOn, fiscal.ErrOutOfRange)
	}
	dated, err := u.deps.Parameters.On(in.PaidOn)
	if errors.Is(err, ErrParametersUnavailable) {
		return TaxpayerProfile{}, DatedParameters{}, RegimeHold{}, invalidField(domain.FieldPaidOn, fiscal.ErrOutOfRange)
	} else if err != nil {
		return TaxpayerProfile{}, DatedParameters{}, RegimeHold{}, err
	}
	hold, ok := profile.holding(in.Regime, in.PaidOn.Period())
	if !ok {
		return TaxpayerProfile{}, DatedParameters{}, RegimeHold{}, regimeNotActiveError()
	}
	return profile, dated, hold, nil
}
