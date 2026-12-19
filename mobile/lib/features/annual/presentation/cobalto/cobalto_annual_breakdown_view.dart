import 'package:control_contable/api/generated/models/annual_breakdown.dart';
import 'package:control_contable/api/generated/models/annual_breakdown_line.dart';
import 'package:control_contable/api/generated/models/annual_breakdown_line_operation.dart';
import 'package:control_contable/api/generated/models/annual_section_status.dart';
import 'package:control_contable/api/generated/models/disclaimer.dart';
import 'package:control_contable/api/generated/models/disclaimer_code.dart';
import 'package:control_contable/api/generated/models/disclaimer_severity.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/annual/presentation/annual_breakdown_view.dart';
import 'package:control_contable/features/annual/presentation/annual_line_tile.dart';
import 'package:control_contable/features/annual/presentation/annual_missing_inputs.dart';
import 'package:control_contable/features/tax_engine/presentation/cobalto/cobalto_breakdown_view.dart';
import 'package:control_contable/features/tax_engine/presentation/cobalto/cobalto_equation.dart';
import 'package:control_contable/features/tax_engine/presentation/estimate_notices.dart';
import 'package:control_contable/features/tax_engine/presentation/regime_estimate_card.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// A loaded annual breakdown in the Cobalto look (PLAN-redesign-cobalto
/// RD-8.2), in reading order: the section, its year, regimes and status,
/// the strong CPA warning above any figure, what is missing (each with the
/// way to complete it), the steps on one card as an equation, the
/// mandatory legend right under them, then the warnings and the
/// informational disclaimers.
///
/// Every amount is the server's line, shown as sent: an operator carries
/// the sign and a result is never recomputed from the steps above it.
class CobaltoAnnualBreakdownView extends StatelessWidget {
  /// Shows [breakdown].
  const new({required this.breakdown, super.key});

  /// The breakdown shown.
  final AnnualBreakdown breakdown;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final section = breakdown.section;
    // The server sends them so; sorting (O(n log n)) guards the order.
    final lines = [...breakdown.lines]..sort((a, b) => a.seq.compareTo(b.seq));
    final blocks = <Widget>[
      AnnualBreakdownHeader(breakdown: breakdown),
      for (final disclaimer in _bySeverity(DisclaimerSeverity.strong))
        CpaReviewBanner(key: _keyOf(disclaimer), disclaimer: disclaimer),
      if (section.cpaReviewPending)
        Text(
          l10n.estimateCpaTopics(cpaTopicsText(l10n, section.cpaTopics)),
          style: text.bodyMedium,
        ),
      if (section.missingInputs.isNotEmpty)
        AnnualMissingInputs(
          missing: section.missingInputs,
          taxpayerId: breakdown.taxpayerId,
          fiscalYear: breakdown.fiscalYear,
        ),
      if (lines.isEmpty)
        Text(l10n.annualBreakdownNoLines, style: text.bodyLarge)
      else
        _LinesCard(
          key: const ValueKey('annual-lines'),
          lines: lines,
          isIncomplete: section.status == AnnualSectionStatus.incomplete,
        ),
      EstimateLegend(text: breakdown.legend, showCpaNote: true),
      for (final disclaimer in _bySeverity(DisclaimerSeverity.warning))
        DisclaimerWarning(key: _keyOf(disclaimer), disclaimer: disclaimer),
      for (final disclaimer in breakdown.disclaimers.where(_isNote))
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

  static Key _keyOf(Disclaimer disclaimer) =>
      disclaimer.code == DisclaimerCode.cpaReviewPending
      ? const ValueKey('cpa-review-banner')
      : ValueKey('disclaimer-${disclaimer.code.json ?? disclaimer.text}');

  Iterable<Disclaimer> _bySeverity(DisclaimerSeverity severity) =>
      breakdown.disclaimers.where((d) => d.severity == severity);
}

/// "Paso a paso": every step of the section on one Cobalto card, the last
/// result in the primary color.
class _LinesCard extends StatelessWidget {
  const new({required this.lines, required this.isIncomplete, super.key});

  final List<AnnualBreakdownLine> lines;
  final bool isIncomplete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final lastResult = lines.lastIndexWhere(
      (line) => line.operation == AnnualBreakdownLineOperation.result,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.colors.surface,
        border: Border.all(color: tokens.colors.border),
        borderRadius: BorderRadius.circular(tokens.radii.card),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.md,
          AppSpacing.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                l10n.cobaltoAnnualLinesTitle,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            for (final (index, line) in lines.indexed)
              _step(l10n, line, isFinal: index == lastResult),
          ],
        ),
      ),
    );
  }

  Widget _step(
    AppLocalizations l10n,
    AnnualBreakdownLine line, {
    required bool isFinal,
  }) {
    final operation = line.operation;
    final regime = line.regimeCode;
    return CobaltoStepLine(
      key: ValueKey('line-${line.seq}'),
      operator: switch (operation) {
        AnnualBreakdownLineOperation.add => EquationOperator.plus,
        AnnualBreakdownLineOperation.subtract => EquationOperator.less,
        AnnualBreakdownLineOperation.result => EquationOperator.equals,
        _ => EquationOperator.none,
      },
      concept: line.concept,
      amountCents: line.amountCents,
      isResult: operation == AnnualBreakdownLineOperation.result,
      isRounding: operation == AnnualBreakdownLineOperation.roundingAdjustment,
      rate: line.rate,
      sourceLabel: annualSourceLabel(l10n, line.source),
      regimeLabel: regime == null ? null : l10n.estimateRegimeCode(regime),
      needsCpaReview: line.needsCpaReview,
      legalBasis: line.legalBasis,
      dependsOnMissingInputs: isIncomplete && !isAnnualRecordsLine(line),
      isFinal: isFinal,
    );
  }
}
