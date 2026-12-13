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

// ValidateAdviceContext confirms taxpayer ownership, the dated parameter range
// and that the selected regime was held on the requested date.
func (u *Expenses) ValidateAdviceContext(ctx context.Context, in AdviceContextInput) error {
	return present("validate expense advice context", u.deps.Tx.ReadOnly(ctx, in.UserID, func(ctx context.Context) error {
		_, _, _, err := u.adviceContext(ctx, in)
		return err
	}))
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
