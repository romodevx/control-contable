import 'package:control_contable/api/generated/models/breakdown.dart';
import 'package:control_contable/api/generated/models/breakdown_line.dart';
import 'package:control_contable/api/generated/models/breakdown_line_operation.dart';
import 'package:control_contable/api/generated/models/breakdown_line_tax.dart';
import 'package:control_contable/api/generated/models/cpa_topic.dart';
import 'package:control_contable/api/generated/models/disclaimer.dart';
import 'package:control_contable/api/generated/models/disclaimer_code.dart';
import 'package:control_contable/api/generated/models/disclaimer_severity.dart';
import 'package:control_contable/api/generated/models/regime_estimate_status.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/tax_engine/domain/breakdown_groups.dart';
import 'package:control_contable/features/tax_engine/domain/estimate_periods.dart';
import 'package:control_contable/features/tax_engine/presentation/breakdown_line_tile.dart';
import 'package:control_contable/features/tax_engine/presentation/cobalto/cobalto_equation.dart';
import 'package:control_contable/features/tax_engine/presentation/cobalto/cobalto_step_line.dart';
import 'package:control_contable/features/tax_engine/presentation/estimate_notices.dart';
import 'package:control_contable/features/tax_engine/presentation/missing_inputs_block.dart';
import 'package:control_contable/features/tax_engine/presentation/regime_estimate_card.dart';
import 'package:control_contable/features/tax_engine/presentation/status_chip.dart';
import 'package:control_contable/features/tax_engine/tax_engine_routes.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// A loaded breakdown as Cobalto "Cómo se calcula" draws it
/// (PLAN-redesign-cobalto RD-7.1), in reading order: the regime and its
/// status, the strong CPA warning above any figure, what is missing (with
/// the way to the data), one card per tax with its steps as an equation,
/// the mandatory legend right under them, then the warnings and the
/// informational disclaimers.
///
/// Every amount is the server's line, shown as sent: an operator carries
/// the sign and a result is never recomputed from the steps above it.
class CobaltoBreakdownView extends StatelessWidget {
  /// Shows [breakdown].
  const new({required this.breakdown, super.key});

  /// Key of the column of blocks.
  static const ValueKey<String> blocksKey = ValueKey('cobalto-breakdown');

  /// The breakdown shown.
  final Breakdown breakdown;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final regime = breakdown.regime;
    final isIncomplete = regime.status == RegimeEstimateStatus.incomplete;
    final explanation = regime.explanation;
    final groups = groupLines(breakdown.lines);
    final blocks = <Widget>[
      _RegimeLine(breakdown: breakdown),
      for (final disclaimer in _bySeverity(DisclaimerSeverity.strong))
        CpaReviewBanner(key: _keyOf(disclaimer), disclaimer: disclaimer),
      if (regime.cpaReviewPending)
        Text(
          l10n.estimateCpaTopics(cpaTopicsText(l10n, regime.cpaTopics)),
          style: text.bodyMedium,
        ),
      if (explanation != null) Text(explanation, style: text.bodyLarge),
      if (isIncomplete && regime.missingInputs.isNotEmpty)
        MissingInputsBlock(
          missing: regime.missingInputs,
          location: TaxEngineRoutes.taxInputs(
            breakdown.taxpayerId,
            regime.regimeCode,
            fiscalYear: fiscalYearOf(breakdown.period),
            field: regime.missingInputs.first.key,
          ),
        ),
      if (groups.isEmpty) Text(l10n.breakdownNoLines, style: text.bodyLarge),
      for (final group in groups)
        _GroupCard(
          key: ValueKey('group-${group.tax.json}'),
          group: group,
          isIncomplete: isIncomplete,
          ivaNettingUnverified: _ivaNettingUnverified(group),
        ),
      EstimateLegend(text: breakdown.legend, showCpaNote: true),
      for (final disclaimer in _bySeverity(DisclaimerSeverity.warning))
        DisclaimerWarning(key: _keyOf(disclaimer), disclaimer: disclaimer),
      for (final disclaimer in breakdown.disclaimers.where(_isNote))
        DisclaimerNote(key: _keyOf(disclaimer), disclaimer: disclaimer),
    ];
    // Each block is its own screen-reader stop (see EstimateView).
    return Column(
      key: blocksKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.sm,
      children: [
        for (final block in blocks) Semantics(container: true, child: block),
      ],
    );
  }

  /// As `BreakdownView`: the month's IVA was netted across regimes by a
  /// rule no CPA has validated yet (OQ-T2).
  bool _ivaNettingUnverified(BreakdownGroup group) {
    if (group.tax != BreakdownLineTax.iva) return false;
    final topics = breakdown.regime.cpaTopics;
    if (topics.contains(CpaTopic.crossRegimeIvaNetting)) return true;
    return !topics.contains(CpaTopic.rifBimonthlyIva) &&
        group.lines.any((line) => line.needsCpaReview);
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

/// The regime's name and status, and the parameters and engine used.
class _RegimeLine extends StatelessWidget {
  const new({required this.breakdown});

  final Breakdown breakdown;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final regime = breakdown.regime;
    final parameters = regime.parameterSet;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.xxs,
      children: [
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xxs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(regime.regimeName, style: text.bodyLarge),
            StatusChip.of(context, regime.status),
          ],
        ),
        Text(
          l10n.breakdownVersions(
            '${parameters.fiscalYear}',
            '${parameters.version}',
            breakdown.engineVersion,
          ),
          style: text.bodySmall,
        ),
      ],
    );
  }
}

/// One tax of the breakdown on a Cobalto card (artboard "ISR", "IVA"): its
/// heading, why the IVA is one payment (OQ-T2), and its steps.
class _GroupCard extends StatelessWidget {
  const new({
    required this.group,
    required this.isIncomplete,
    required this.ivaNettingUnverified,
    super.key,
  });

  final BreakdownGroup group;
  final bool isIncomplete;
  final bool ivaNettingUnverified;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final muted = text.bodyMedium?.copyWith(color: tokens.colors.muted);
    final notes = switch (group.tax) {
      BreakdownLineTax.iva => [
        l10n.breakdownIvaHelp,
        if (ivaNettingUnverified) l10n.breakdownIvaNettingUnverified,
      ],
      BreakdownLineTax.withholding => [l10n.breakdownWithholdingsHelp],
      BreakdownLineTax.isr || BreakdownLineTax.$unknown => const <String>[],
    };
    final lastResult = group.lines.lastIndexWhere(
      (line) => line.operation == BreakdownLineOperation.result,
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
              child: Text(_title(l10n), style: text.titleMedium),
            ),
            for (final note in notes)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xxs),
                child: Text(note, style: muted),
              ),
            const SizedBox(height: AppSpacing.xs),
            for (final (index, line) in group.lines.indexed)
              CobaltoBreakdownLine(
                key: ValueKey('line-${line.seq}'),
                line: line,
                isFinal: index == lastResult,
                dependsOnMissingInputs: isIncomplete && !isRecordsLine(line),
              ),
          ],
        ),
      ),
    );
  }

  String _title(AppLocalizations l10n) => switch (group.tax) {
    BreakdownLineTax.iva => l10n.breakdownGroupIva,
    BreakdownLineTax.withholding => l10n.estimateWithholdingsToRemit,
    BreakdownLineTax.isr || BreakdownLineTax.$unknown => l10n.breakdownGroupIsr,
  };
}

/// One step of a monthly breakdown as a [CobaltoStepLine]: the server's
/// operation as the operator, its concept, amount, rate, source, CPA mark
/// and legal basis.
class CobaltoBreakdownLine extends StatelessWidget {
  /// The line of [line].
  const new({
    required this.line,
    required this.dependsOnMissingInputs,
    this.isFinal = false,
    super.key,
  });

  /// The server's step.
  final BreakdownLine line;

  /// Whether the figure depends on inputs the server reported missing.
  final bool dependsOnMissingInputs;

  /// Whether this is the group's final result.
  final bool isFinal;

  @override
  Widget build(BuildContext context) {
    final operation = line.operation;
    return CobaltoStepLine(
      operator: switch (operation) {
        BreakdownLineOperation.add => EquationOperator.plus,
        BreakdownLineOperation.subtract => EquationOperator.less,
        BreakdownLineOperation.result => EquationOperator.equals,
        _ => EquationOperator.none,
      },
      concept: line.concept,
      amountCents: line.amountCents,
      isResult: operation == BreakdownLineOperation.result,
      isRounding: operation == BreakdownLineOperation.roundingAdjustment,
      rate: line.rate,
      sourceLabel: breakdownSourceLabel(line, AppLocalizations.of(context)),
      needsCpaReview: line.needsCpaReview,
      legalBasis: line.legalBasis,
      dependsOnMissingInputs: dependsOnMissingInputs,
      isFinal: isFinal,
    );
  }
}
