import 'package:control_contable/api/generated/models/disclaimer.dart';
import 'package:control_contable/api/generated/models/disclaimer_code.dart';
import 'package:control_contable/api/generated/models/disclaimer_severity.dart';
import 'package:control_contable/api/generated/models/tax_result.dart';
import 'package:control_contable/api/generated/models/tax_result_outcome.dart';
import 'package:control_contable/api/generated/models/taxpayer_estimate.dart';
import 'package:control_contable/api/generated/models/taxpayer_iva_components.dart';
import 'package:control_contable/core/records/record_month.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/hero_card.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/tax_engine/domain/iva.dart';
import 'package:control_contable/features/tax_engine/presentation/cobalto/cobalto_equation.dart';
import 'package:control_contable/features/tax_engine/presentation/cobalto/cobalto_regime_card.dart';
import 'package:control_contable/features/tax_engine/presentation/estimate_notices.dart';
import 'package:control_contable/features/tax_engine/presentation/estimate_states.dart';
import 'package:control_contable/features/taxpayers/domain/periods.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// A loaded estimate as DetalleEstimado draws it (PLAN-redesign-cobalto
/// RD-7.1), in reading order: the strong CPA warning above any figure, one
/// card per regime, the month's single IVA (taxpayer level), the total to
/// pay with its due date, the mandatory legend right under it, then the
/// warnings and the informational disclaimers.
///
/// Every amount is a server field (§6): the regimes' own figures, the
/// equation's lines (`totals.iva_components`) and result (`totals.iva`),
/// and the total (`totals.total_payable_rounded_cents`) with its ISR, IVA
/// and withholdings. Nothing is added or subtracted here, so figures that
/// do not reconcile still show the server's.
class CobaltoEstimateView extends StatelessWidget {
  /// Shows [estimate].
  const new({required this.estimate, super.key});

  /// Key of the column of blocks.
  static const ValueKey<String> blocksKey = ValueKey('cobalto-estimate');

  /// Key of the total-to-pay hero.
  static const ValueKey<String> totalKey = ValueKey('cobalto-estimate-total');

  /// Key of the month's IVA card.
  static const ValueKey<String> ivaKey = ValueKey('cobalto-estimate-iva');

  /// The estimate shown.
  final TaxpayerEstimate estimate;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final month = MaterialLocalizations.of(context)
        .formatMonthYear(periodMonth(estimate.period));
    if (estimate.regimes.isEmpty) {
      return EstimateMessage(message: l10n.estimateNoRegimes(month));
    }
    final components = estimate.totals.ivaComponents;
    final ivaContributors = ivaContributorsOf(estimate);
    final notes = estimate.disclaimers.where(
      (d) =>
          d.severity == DisclaimerSeverity.info ||
          d.severity == DisclaimerSeverity.$unknown,
    );
    // Each block is its own screen-reader stop; without containers the
    // whole estimate merges into one node read as a single blob.
    return Column(
      key: blocksKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.sm,
      children: [
        for (final block in [
          for (final disclaimer in _bySeverity(DisclaimerSeverity.strong))
            CpaReviewBanner(key: _keyOf(disclaimer), disclaimer: disclaimer),
          for (final regime in estimate.regimes)
            CobaltoRegimeCard(
              key: ValueKey('regime-${regime.regimeCode}'),
              regime: regime,
              taxpayerId: estimate.taxpayerId,
              period: estimate.period,
            ),
          if (components != null && ivaContributors > 0)
            _IvaCard(
              key: ivaKey,
              components: components,
              iva: estimate.totals.iva,
              month: month,
              contributors: ivaContributors,
              isIncomplete: isEstimateIncomplete(estimate),
            ),
          _TotalHero(key: totalKey, estimate: estimate),
          EstimateLegend(text: estimate.legend, showCpaNote: true),
          for (final disclaimer in _bySeverity(DisclaimerSeverity.warning))
            DisclaimerWarning(key: _keyOf(disclaimer), disclaimer: disclaimer),
          for (final disclaimer in notes)
            DisclaimerNote(key: _keyOf(disclaimer), disclaimer: disclaimer),
        ])
          Semantics(container: true, child: block),
      ],
    );
  }

  /// Codes are unique per estimate; an unknown one keys by its text.
  static Key _keyOf(Disclaimer disclaimer) =>
      disclaimer.code == DisclaimerCode.cpaReviewPending
      ? const ValueKey('cpa-review-banner')
      : ValueKey('disclaimer-${disclaimer.code.json ?? disclaimer.text}');

  Iterable<Disclaimer> _bySeverity(DisclaimerSeverity severity) =>
      estimate.disclaimers.where((d) => d.severity == severity);
}

/// The month's single IVA (artboard "IVA · Solo diciembre"): the server's
/// taxpayer-level equation and, when several regimes feed it, why it is
/// one payment.
class _IvaCard extends StatelessWidget {
  const new({
    required this.components,
    required this.iva,
    required this.month,
    required this.contributors,
    required this.isIncomplete,
    super.key,
  });

  final TaxpayerIvaComponents components;
  final TaxResult iva;
  final String month;
  final int contributors;
  final bool isIncomplete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final text = Theme.of(context).textTheme;
    final muted = text.bodyMedium?.copyWith(color: colors.muted);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(tokens.radii.card),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.xs,
          children: [
            Wrap(
              spacing: AppSpacing.xs,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    l10n.cobaltoEstimateIvaTitle,
                    style: text.titleMedium,
                  ),
                ),
                Text(l10n.cobaltoEstimateIvaPeriod(month), style: muted),
              ],
            ),
            CobaltoIvaEquation(
              components: components,
              iva: iva,
              isIncomplete: isIncomplete,
            ),
            if (contributors > 1)
              Text(l10n.estimateIvaConsolidated(contributors), style: muted),
          ],
        ),
      ),
    );
  }
}

/// The total to pay (artboard "Total a pagar"): the server's total split
/// into big pesos and small cents, its ISR, IVA (or saldo a favor) and
/// withholdings as chips, and the due date, which stays on this screen
/// (§8.2). "Incompleto" (badge, note and every chip marked) when any
/// regime misses inputs.
class _TotalHero extends StatelessWidget {
  const new({required this.estimate, super.key});

  final TaxpayerEstimate estimate;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final totals = estimate.totals;
    final isIncomplete = isEstimateIncomplete(estimate);
    HeroChip chip(TaxResult result, String payable, String inFavor) {
      final shown = result.outcome == TaxResultOutcome.inFavor
          ? HeroChip(label: inFavor, amountCents: result.amountCents.abs())
          : HeroChip(label: payable, amountCents: result.payableRoundedCents);
      return isIncomplete
          ? HeroChip(
              label: l10n.estimateIncompleteAmount(shown.label),
              amountCents: shown.amountCents,
            )
          : shown;
    }

    final withholdings = totals.withholdingsToRemitCents;
    return CobaltoHeroCard(
      label: l10n.cobaltoEstimateTotalLabel,
      amountCents: totals.totalPayableRoundedCents,
      badge: isIncomplete ? l10n.estimateIncomplete : null,
      chips: [
        chip(totals.isr, l10n.cobaltoHomeHeroIsr, l10n.estimateIsrInFavor),
        chip(totals.iva, l10n.cobaltoHomeHeroIva, l10n.estimateIvaInFavor),
        if (withholdings > 0)
          HeroChip(
            label: isIncomplete
                ? l10n.estimateIncompleteAmount(
                    l10n.estimateWithholdingsToRemit,
                  )
                : l10n.estimateWithholdingsToRemit,
            amountCents: withholdings,
          ),
      ],
      notes: [
        if (isIncomplete) l10n.estimateTotalsIncomplete,
        l10n.estimateDueDate(parseBusinessDate(estimate.dueDate)),
        l10n.estimateDueDateNote,
      ],
    );
  }
}
