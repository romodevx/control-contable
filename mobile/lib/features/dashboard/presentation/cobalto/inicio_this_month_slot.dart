import 'package:control_contable/api/generated/models/dashboard_month.dart';
import 'package:control_contable/api/generated/models/tax_result.dart';
import 'package:control_contable/api/generated/models/taxpayer_estimate.dart';
import 'package:control_contable/api/generated/models/taxpayer_estimate_status.dart';
import 'package:control_contable/api/generated/models/taxpayer_iva_components.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/dashboard/presentation/month_card.dart';
import 'package:control_contable/features/tax_engine/domain/iva.dart';
import 'package:control_contable/features/tax_engine/presentation/cobalto/cobalto_equation.dart';
import 'package:control_contable/features/tax_engine/presentation/money_row.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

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
                  CobaltoIvaEquation(
                    key: InicioThisMonthSlot.equationKey,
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
