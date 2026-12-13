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
		_, profile, err := u.profile(ctx, in.UserID, in.TaxpayerID)
		if err != nil {
			return err
		}
		today, err := u.today()
		if err != nil {
			return err
		}
		if in.PaidOn.IsZero() || in.PaidOn.Before(fiscal.MinRecordDate) || in.PaidOn.After(today) {
			return invalidField(domain.FieldPaidOn, fiscal.ErrOutOfRange)
		}
		dated, err := u.deps.Parameters.On(in.PaidOn)
		if errors.Is(err, ErrParametersUnavailable) {
			return invalidField(domain.FieldPaidOn, fiscal.ErrOutOfRange)
		} else if err != nil {
			return err
		}
		hold, ok := profile.holding(in.Regime, in.PaidOn.Period())
		if !ok {
			return regimeNotActiveError()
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
			Legend:        domain.Legend,
		}
		return nil
	})
	if err != nil {
		return AdviceFacts{}, present("read expense advice facts", err)
	}
	return out, nil
}
