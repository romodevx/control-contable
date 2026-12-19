import 'package:control_contable/api/generated/models/dashboard_month.dart';
import 'package:control_contable/api/generated/models/tax_result.dart';
import 'package:control_contable/api/generated/models/tax_result_outcome.dart';
import 'package:control_contable/api/generated/models/taxpayer_estimate.dart';
import 'package:control_contable/api/generated/models/taxpayer_estimate_status.dart';
import 'package:control_contable/api/generated/models/taxpayer_iva_components.dart';
import 'package:control_contable/core/forms/money.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/dashboard/presentation/month_card.dart';
import 'package:control_contable/features/tax_engine/domain/iva.dart';
import 'package:control_contable/features/tax_engine/domain/money_format.dart';
import 'package:control_contable/features/tax_engine/presentation/money_row.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Width of the operator column of the IVA equation (artboard: 16 px).
const double _operatorWidth = 16;

/// Thickness of the rule above the equation's result (artboard: 2 px).
const double _resultRuleThickness = 2;

/// Cobalto Inicio's "Este mes" (PLAN-redesign-cobalto RD-3.4, §6): the
/// month's income and expenses before IVA, the IVA charged and paid under
/// them, and the worked equation
/// *IVA que cobraste − IVA que pagaste (− retenido) (− definitivo) = IVA a
/// pagar | a favor*, with the server's legend under it.
///
/// Every figure is a server field: the lines are
/// `estimate.totals.iva_components` and the result is `estimate.totals.iva`.
/// Nothing is added, subtracted or derived here (ADR-0002 amendment 3), so
/// lines that do not reconcile still show the server's result.
///
/// An incomplete estimate (taxpayer status or any regime) marks the
/// result "(incompleto)" and adds the hero's note, so no IVA figure reads
/// as final.
///
/// Without `iva_components` (an older server) or without an estimate it
/// keeps the old [MonthCard]. An informational month, like the hero, shows
/// no IVA figure: only the month's income and expenses.
class InicioThisMonthSlot extends StatelessWidget {
  /// "Este mes" for [month] and the server's [estimate] at [status].
  const new({
    required this.month,
    required this.status,
    this.estimate,
    this.legend,
    super.key,
  });

  /// Key of the IVA equation block.
  static const ValueKey<String> equationKey = ValueKey('inicio-iva-equation');

  /// This month's figures, from the server.
  final DashboardMonth month;

  /// The server's estimate for the month, when the engine is on.
  final TaxpayerEstimate? estimate;

  /// The taxpayer-level status (the trend's last point).
  final TaxpayerEstimateStatus status;

  /// The server's legend.
  final String? legend;

  @override
  Widget build(BuildContext context) {
    final estimate = this.estimate;
    final components = estimate?.totals.ivaComponents;
    if (estimate == null || components == null) return MonthCard(month: month);
    final showsIva =
        status != TaxpayerEstimateStatus.informational &&
        status != TaxpayerEstimateStatus.none;
    return _ThisMonth(
      month: month,
      components: showsIva ? components : null,
      iva: estimate.totals.iva,
      isIncomplete: isEstimateIncomplete(estimate, taxpayerStatus: status),
      legend: legend,
    );
  }
}

/// The Cobalto card; [components] `null` draws no IVA figure.
class _ThisMonth extends StatelessWidget {
  const new({
    required this.month,
    required this.components,
    required this.iva,
    required this.isIncomplete,
    required this.legend,
  });

  final DashboardMonth month;
  final TaxpayerIvaComponents? components;
  final TaxResult iva;
  final bool isIncomplete;
  final String? legend;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final text = Theme.of(context).textTheme;
    final components = this.components;
    final income = month.incomeCents;
    final expense = month.expenseCents;
    final detailStyle = text.bodyMedium?.copyWith(color: colors.muted);
    final totalLabelStyle = text.bodyLarge?.copyWith(color: colors.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.xs,
      children: [
        Semantics(
          header: true,
          child: Text(l10n.dashboardMonthTitle, style: text.titleMedium),
        ),
        DecoratedBox(
          key: const ValueKey('inicio-this-month'),
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border.all(color: colors.border),
            borderRadius: BorderRadius.circular(tokens.radii.card),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (income != null)
                  MoneyRow(
                    label: l10n.cobaltoMonthIncome,
                    centavos: income,
                    labelStyle: totalLabelStyle,
                    amountStyle: text.bodyLarge?.copyWith(color: colors.income),
                  ),
                if (components != null && income != null)
                  MoneyRow(
                    label: l10n.cobaltoMonthIvaCharged,
                    centavos: components.chargedCollectedCents,
                    labelStyle: detailStyle,
                    amountStyle: detailStyle,
                  ),
                if (expense != null)
                  MoneyRow(
                    label: l10n.cobaltoMonthExpense,
                    centavos: expense,
                    labelStyle: totalLabelStyle,
                    amountStyle: text.bodyLarge?.copyWith(
                      color: colors.expense,
                    ),
                  ),
                if (components != null && expense != null)
                  MoneyRow(
                    label: l10n.cobaltoMonthIvaCreditable,
                    centavos: components.creditablePaidCents,
                    labelStyle: detailStyle,
                    amountStyle: detailStyle,
                  ),
                if (components != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  _IvaEquation(
                    components: components,
                    iva: iva,
                    isIncomplete: isIncomplete,
                  ),
                ],
              ],
            ),
          ),
        ),
        if (components != null) EstimateLegend(text: legend),
      ],
    );
  }
}

/// How the month's IVA is reached, line by line, from the server.
class _IvaEquation extends StatelessWidget {
  const new({
    required this.components,
    required this.iva,
    required this.isIncomplete,
  });

  final TaxpayerIvaComponents components;
  final TaxResult iva;

  /// Whether the result depends on missing inputs (marked, with a note).
  final bool isIncomplete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final text = Theme.of(context).textTheme;
    final inFavor = iva.outcome == TaxResultOutcome.inFavor;
    final withheld = components.withheldFromTaxpayerCents;
    final excluded = components.definitiveExcludedCents;
    final resultStyle = text.bodyLarge?.copyWith(
      color: inFavor ? colors.favor : colors.primary,
      fontWeight: FontWeight.w700,
    );
    final resultLabel = inFavor
        ? l10n.cobaltoIvaEquationInFavor
        : l10n.cobaltoIvaEquationPayable;
    final noteStyle = text.bodyMedium?.copyWith(color: colors.muted);
    final note = switch (ivaEquationNoteOf(iva.outcome, components)) {
      IvaEquationNote.inFavor => l10n.cobaltoIvaEquationInFavorNote,
      IvaEquationNote.payable => l10n.cobaltoIvaEquationPayableNote,
      IvaEquationNote.payableWithheld =>
        l10n.cobaltoIvaEquationPayableWithheldNote,
    };
    return Semantics(
      key: InicioThisMonthSlot.equationKey,
      container: true,
      explicitChildNodes: true,
      label: l10n.cobaltoIvaEquationTitle,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.bg,
          borderRadius: BorderRadius.circular(tokens.radii.control),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.sm,
            AppSpacing.xs,
            AppSpacing.sm,
            AppSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _EquationLine(
                label: l10n.cobaltoIvaEquationCharged,
                centavos: components.chargedCollectedCents,
              ),
              _EquationLine.less(
                label: l10n.cobaltoIvaEquationCreditable,
                centavos: components.creditablePaidCents,
              ),
              if (withheld > 0)
                _EquationLine.less(
                  label: l10n.cobaltoIvaEquationWithheld,
                  centavos: withheld,
                ),
              if (excluded > 0)
                _EquationLine.less(
                  label: l10n.cobaltoIvaEquationExcluded,
                  centavos: excluded,
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
                child: Divider(
                  height: _resultRuleThickness,
                  thickness: _resultRuleThickness,
                  color: colors.text,
                ),
              ),
              // As the hero: a saldo a favor shows its absolute amount.
              _EquationLine.result(
                label: isIncomplete
                    ? l10n.estimateIncompleteAmount(resultLabel)
                    : resultLabel,
                centavos: inFavor
                    ? iva.amountCents.abs()
                    : iva.payableRoundedCents,
                style: resultStyle,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(note, style: noteStyle),
              if (isIncomplete) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(l10n.estimateTotalsIncomplete, style: noteStyle),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The operator of an equation line: none, minus or equals.
enum _Operator { none, less, equals }

/// One line of the equation: its operator, then [label] and [centavos] in
/// a [MoneyRow], read as one phrase ("menos IVA que pagaste en gastos:
/// 1,974 pesos con 40 centavos").
class _EquationLine extends StatelessWidget {
  const new({required this.label, required this.centavos})
    : operator = _Operator.none,
      style = null;

  const new less({required this.label, required this.centavos})
    : operator = _Operator.less,
      style = null;

  const new result({
    required this.label,
    required this.centavos,
    required this.style,
  }) : operator = _Operator.equals;

  final String label;
  final int centavos;
  final _Operator operator;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.tokens.colors;
    final phrase = '$label: ${spokenMoney(centavos)}';
    final spoken = switch (operator) {
      _Operator.none => phrase,
      _Operator.less => l10n.cobaltoIvaEquationLess(phrase),
      _Operator.equals => l10n.cobaltoIvaEquationEquals(phrase),
    };
    final glyph = switch (operator) {
      _Operator.none => '',
      _Operator.less => minusSign,
      _Operator.equals => '=',
    };
    final glyphStyle = (style ?? Theme.of(context).textTheme.bodyLarge)
        ?.copyWith(
          color: style?.color ?? colors.muted,
          fontWeight: FontWeight.w600,
        );
    return Semantics(
      container: true,
      label: spoken,
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          SizedBox(
            width: MediaQuery.textScalerOf(context).scale(_operatorWidth),
            child: Text(glyph, style: glyphStyle),
          ),
          Expanded(
            child: MoneyRow(
              label: label,
              centavos: centavos,
              labelStyle: style,
              amountStyle: style,
            ),
          ),
        ],
      ),
    );
  }
}
