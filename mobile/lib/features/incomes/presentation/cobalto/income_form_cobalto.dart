import 'package:control_contable/core/widgets/cobalto/form_card.dart';
import 'package:control_contable/features/incomes/application/income_form_model.dart';
import 'package:control_contable/features/incomes/presentation/income_form_fields.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// The income fields in the AgregarIngreso layout (PLAN-redesign-cobalto
/// RD-5.1): "Datos del ingreso" (dates, then the regime and activity when
/// there is a choice), "Montos" (the amount with its live total, how it is
/// taxed, who was billed and the derived withholding [card]), then "Más
/// detalles". The same fields as [incomeFormFields]; only the grouping
/// changes.
List<Widget> cobaltoIncomeFormSections(
  BuildContext context, {
  required IncomeFormModel model,
  required Widget card,
  required bool moreOpen,
  required VoidCallback onToggleMore,
}) {
  final l10n = AppLocalizations.of(context);
  final parts = incomeFormParts(
    context,
    model: model,
    moreOpen: moreOpen,
    onToggleMore: onToggleMore,
  );
  return [
    CobaltoFormCard(
      title: l10n.cobaltoIncomeDataSection,
      children: [...parts.dates, ...parts.choices],
    ),
    CobaltoFormCard(
      title: l10n.cobaltoAmountsSection,
      children: [parts.amount, ...parts.taxation, ...parts.counterparty, card],
    ),
    parts.more,
  ];
}
