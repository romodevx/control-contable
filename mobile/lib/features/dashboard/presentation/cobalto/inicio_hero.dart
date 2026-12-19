import 'dart:async';

import 'package:control_contable/api/generated/models/disclaimer_severity.dart';
import 'package:control_contable/api/generated/models/tax_result.dart';
import 'package:control_contable/api/generated/models/tax_result_outcome.dart';
import 'package:control_contable/api/generated/models/taxpayer_estimate.dart';
import 'package:control_contable/api/generated/models/taxpayer_estimate_status.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/hero_card.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/tax_engine/domain/iva.dart';
import 'package:control_contable/features/tax_engine/presentation/estimate_notices.dart';
import 'package:control_contable/features/tax_engine/tax_engine_routes.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Cobalto Inicio's estimate (PLAN-redesign-cobalto RD-3.3), in reading
/// order: the strong CPA banner (kept, §8.3), the hero, and the mandatory
/// legend with "Valídalo con tu contador antes de pagar." right under it.
///
/// Every amount is a server field of `estimate.totals`: the total to pay,
/// ISR, IVA (or its saldo a favor) and, when > 0, the withholdings to
/// remit. Nothing is summed here. "Incompleto" (badge, note and every
/// chip marked) when any regime misses inputs; an informational month
/// shows an explanation and no amount.
class InicioHero extends StatelessWidget {
  /// The hero of [estimate] with the taxpayer-level [status].
  const new({
    required this.estimate,
    required this.status,
    required this.legend,
    super.key,
  });

  /// The server's estimate for the month.
  final TaxpayerEstimate estimate;

  /// The taxpayer-level status (the trend's last point).
  final TaxpayerEstimateStatus status;

  /// The server's legend.
  final String legend;

  @override
  Widget build(BuildContext context) {
    final strong = estimate.disclaimers.where(
      (d) => d.severity == DisclaimerSeverity.strong,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.sm,
      children: [
        for (final disclaimer in strong)
          CpaReviewBanner(
            key: const ValueKey('cpa-review-banner'),
            disclaimer: disclaimer,
          ),
        if (status == TaxpayerEstimateStatus.informational)
          const _InformationalCard(onDetail: _openEstimate)
        else ...[
          _hero(context),
          EstimateLegend(text: legend, showCpaNote: true),
        ],
      ],
    );
  }

  Widget _hero(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final totals = estimate.totals;
    final isIncomplete = isEstimateIncomplete(estimate, taxpayerStatus: status);
    final ivaContributors = ivaContributorsOf(estimate);
    return CobaltoHeroCard(
      label: l10n.cobaltoHomeHeroLabel,
      amountCents: totals.totalPayableRoundedCents,
      badge: isIncomplete
          ? l10n.estimateIncomplete
          : (status == TaxpayerEstimateStatus.partial
                ? l10n.estimatePartial
                : null),
      chips: [
        _chip(totals.isr, l10n.cobaltoHomeHeroIsr, l10n.estimateIsrInFavor),
        _chip(totals.iva, l10n.cobaltoHomeHeroIva, l10n.estimateIvaInFavor),
        if (totals.withholdingsToRemitCents > 0)
          HeroChip(
            label: l10n.estimateWithholdingsToRemit,
            amountCents: totals.withholdingsToRemitCents,
          ),
      ].map((chip) => isIncomplete ? _marked(chip, l10n) : chip).toList(),
      notes: [
        if (isIncomplete) l10n.estimateTotalsIncomplete,
        if (ivaContributors > 1) l10n.estimateIvaConsolidated(ivaContributors),
      ],
      onDetail: () => _openEstimate(context),
      detailLabel: isIncomplete ? l10n.dashboardCompleteData : null,
    );
  }

  /// A tax as "a pagar" or, for a negative result, "saldo a favor" (never
  /// counted as a payment, PRD US-X1).
  static HeroChip _chip(TaxResult result, String payable, String inFavor) =>
      result.outcome == TaxResultOutcome.inFavor
      ? HeroChip(label: inFavor, amountCents: result.amountCents.abs())
      : HeroChip(label: payable, amountCents: result.payableRoundedCents);

  /// [chip] labeled "(incompleto)": its figure depends on missing inputs.
  static HeroChip _marked(HeroChip chip, AppLocalizations l10n) => HeroChip(
    label: l10n.estimateIncompleteAmount(chip.label),
    amountCents: chip.amountCents,
  );

  /// The estimate screen opens on the current month, the one Inicio shows.
  static void _openEstimate(BuildContext context) =>
      unawaited(context.push<void>(TaxEngineRoutes.estimate));
}

/// Only informational regimes this month: no amount to show, why, and the
/// way to the estimate.
class _InformationalCard extends StatelessWidget {
  const new({required this.onDetail});

  final void Function(BuildContext context) onDetail;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      key: const ValueKey('inicio-informational'),
      decoration: BoxDecoration(
        color: tokens.colors.surface,
        border: Border.all(color: tokens.colors.border),
        borderRadius: BorderRadius.circular(tokens.radii.card),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.md,
          AppSpacing.lg,
          AppSpacing.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpacing.xs,
          children: [
            Semantics(
              header: true,
              child: Text(
                l10n.cobaltoHomeInformationalTitle,
                style: text.titleMedium,
              ),
            ),
            Text(
              l10n.dashboardInformational,
              style: text.bodyMedium?.copyWith(color: tokens.colors.muted),
            ),
            TextButton(
              onPressed: () => onDetail(context),
              child: Text(l10n.cobaltoHeroDetail),
            ),
          ],
        ),
      ),
    );
  }
}
