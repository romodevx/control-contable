import 'package:control_contable/core/widgets/cobalto/form_card.dart';
import 'package:control_contable/features/expenses/presentation/expense_form_fields.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// The expense fields in the Capturar layout (PLAN-redesign-cobalto
/// RD-5.2): "Datos del gasto" (category, date, payment, CFDI and the
/// regime with a choice), "Montos" (the amount with its live total, the
/// IVA rate, a persona moral's supplier and derived withholding card),
/// "¿Es deducible?" (the category hint, the mandatory legend and the AI
/// advice entry), then "Más detalles". The same fields as
/// [expenseFormFields]; only the grouping changes.
List<Widget> cobaltoExpenseFormSections(
  BuildContext context,
  ExpenseFormParts parts,
) {
  final l10n = AppLocalizations.of(context);
  return [
    CobaltoFormCard(
      title: l10n.cobaltoExpenseDataSection,
      children: [parts.category, ...parts.payment, ...parts.regime],
    ),
    CobaltoFormCard(
      title: l10n.cobaltoAmountsSection,
      children: [parts.amount, ...parts.ivaRate, ...parts.supplier],
    ),
    CobaltoFormCard(
      title: l10n.cobaltoDeductibleSection,
      children: parts.deductibility,
    ),
    parts.more,
  ];
}
