import 'dart:async';

import 'package:control_contable/api/generated/models/annual_estimate.dart';
import 'package:control_contable/api/generated/models/annual_section_status.dart';
import 'package:control_contable/api/generated/models/annual_year_status.dart';
import 'package:control_contable/api/generated/models/disclaimer.dart';
import 'package:control_contable/api/generated/models/disclaimer_code.dart';
import 'package:control_contable/api/generated/models/disclaimer_severity.dart';
import 'package:control_contable/api/generated/models/person_type.dart';
import 'package:control_contable/core/records/record_month.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/widgets/cobalto/hero_card.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/annual/annual_routes.dart';
import 'package:control_contable/features/annual/domain/annual_headline.dart';
import 'package:control_contable/features/annual/presentation/annual_breakdown_button.dart';
import 'package:control_contable/features/annual/presentation/annual_headline_card.dart';
import 'package:control_contable/features/annual/presentation/annual_inputs_block.dart';
import 'package:control_contable/features/annual/presentation/annual_labels.dart';
import 'package:control_contable/features/annual/presentation/annual_section_card.dart';
import 'package:control_contable/features/tax_engine/presentation/estimate_notices.dart';
import 'package:control_contable/features/tax_engine/presentation/estimate_states.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// A loaded annual estimate as DetalleAnual draws it (PLAN-redesign-cobalto
/// RD-8.2), in reading order: the strong CPA banner above every figure,
/// one Cobalto hero per headline balance, the mandatory legend with the
/// CPA line right under them (§8.1), the warnings, "Datos para tu anual",
/// one card per section, then the informational disclaimers.
///
/// Every amount is the server's (§6): a balance is `tax.balance`, never
/// derived from the figures above it, so figures that do not reconcile
/// still show the server's balance.
class CobaltoAnnualView extends StatelessWidget {
  /// Shows [estimate].
  const new({required this.estimate, super.key});

  /// The estimate shown.
  final AnnualEstimate estimate;

  @override
  Widget build(BuildContext context) {
    if (estimate.sections.isEmpty) {
      return EstimateMessage(
        message: AppLocalizations.of(context)
            .annualNoSections('${estimate.fiscalYear}'),
      );
    }
    final headline = {for (final kind in estimate.headlineSections) kind.json};
    final blocks = <Widget>[
      for (final disclaimer in _bySeverity(DisclaimerSeverity.strong))
        CpaReviewBanner(key: _keyOf(disclaimer), disclaimer: disclaimer),
      _Headline(key: const ValueKey('annual-headline'), estimate: estimate),
      EstimateLegend(text: estimate.legend, showCpaNote: true),
      for (final disclaimer in _bySeverity(DisclaimerSeverity.warning))
        DisclaimerWarning(key: _keyOf(disclaimer), disclaimer: disclaimer),
      AnnualInputsBlock(
        key: const ValueKey('annual-inputs'),
        estimate: estimate,
      ),
      for (final section in estimate.sections)
        AnnualSectionCard(
          key: annualSectionKeyOf(section),
          section: section,
          taxpayerId: estimate.taxpayerId,
          fiscalYear: estimate.fiscalYear,
          isPersonaMoral: estimate.personType == PersonType.moral,
          showsBreakdownLink: !headline.contains(section.kind.json),
        ),
      for (final disclaimer in estimate.disclaimers.where(_isNote))
        DisclaimerNote(key: _keyOf(disclaimer), disclaimer: disclaimer),
    ];
    // Each block is its own screen-reader stop (see EstimateView).
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.sm,
      children: [
        for (final block in blocks) Semantics(container: true, child: block),
      ],
    );
  }

  static bool _isNote(Disclaimer disclaimer) =>
      disclaimer.severity == DisclaimerSeverity.info ||
      disclaimer.severity == DisclaimerSeverity.$unknown;

  /// Codes are unique per estimate; an unknown one keys by its text.
  static Key _keyOf(Disclaimer disclaimer) =>
      disclaimer.code == DisclaimerCode.cpaReviewPending
      ? const ValueKey('cpa-review-banner')
      : ValueKey('disclaimer-${disclaimer.code.json ?? disclaimer.text}');

  Iterable<Disclaimer> _bySeverity(DisclaimerSeverity severity) =>
      estimate.disclaimers.where((d) => d.severity == severity);
}

/// One Cobalto hero per headline section (a PM's two each on its own,
/// never netted); with none, the old card says so: no balance is invented.
class _Headline extends StatelessWidget {
  const new({required this.estimate, super.key});

  final AnnualEstimate estimate;

  @override
  Widget build(BuildContext context) {
    final sections = headlineSections(estimate);
    if (sections.isEmpty) return AnnualHeadlineCard(estimate: estimate);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.sm,
      children: [
        for (final headline in sections)
          _BalanceHero(
            headline: headline,
            estimate: estimate,
            showsTitle: sections.length > 1,
          ),
      ],
    );
  }
}

/// A headline balance (artboard "Saldo a cargo · Estimado"): the server's
/// amount split into big pesos and small cents, its deadline, and the way
/// to its breakdown.
class _BalanceHero extends StatelessWidget {
  const new({
    required this.headline,
    required this.estimate,
    required this.showsTitle,
  });

  final HeadlineSection headline;
  final AnnualEstimate estimate;
  final bool showsTitle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final (:section, :tax) = headline;
    final kind = balanceKindText(l10n, tax.balance.kind);
    final deadline = section.deadline ?? estimate.deadline;
    final dueOn = deadline == null ? null : parseBusinessDate(deadline);
    final isIncomplete = section.status == AnnualSectionStatus.incomplete;
    final computed = computedKindOf(section.kind);
    return CobaltoHeroCard(
      label: showsTitle ? '${sectionTitle(l10n, section)} · $kind' : kind,
      amountCents: tax.balance.amountCents,
      badge: isIncomplete
          ? l10n.estimateIncomplete
          : l10n.cobaltoAnnualEstimated,
      notes: [
        if (isIncomplete) l10n.estimateTotalsIncomplete,
        if (estimate.yearStatus == AnnualYearStatus.inProgress)
          l10n.annualYearInProgress,
        if (dueOn != null) ...[
          l10n.estimateDueDate(dueOn),
          l10n.estimateDueDateNote,
        ],
      ],
      detailLabel: l10n.annualViewBreakdown,
      onDetail: computed == null
          ? null
          : () => unawaited(
              context.push<void>(
                AnnualRoutes.breakdown(
                  estimate.taxpayerId,
                  estimate.fiscalYear,
                  computed,
                ),
              ),
            ),
    );
  }
}
