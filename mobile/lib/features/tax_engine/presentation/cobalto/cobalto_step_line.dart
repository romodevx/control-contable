import 'package:control_contable/api/generated/models/citation.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/features/tax_engine/domain/rate_percent.dart';
import 'package:control_contable/features/tax_engine/presentation/citation_disclosure.dart';
import 'package:control_contable/features/tax_engine/presentation/cobalto/cobalto_equation.dart';
import 'package:control_contable/features/tax_engine/presentation/computation_line_tile.dart';
import 'package:control_contable/features/tax_engine/presentation/status_chip.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Indent of a line's captions: the width of the operator column.
const double _operatorIndent = 16;

/// One step of a computation as an equation line (artboard rows; the
/// monthly "Cómo se calcula" and the annual breakdown): the [operator],
/// the server's [concept] and [amountCents] (marked "(incompleto)" when it
/// depends on missing inputs), then the [rate] of a multiplication, the
/// rounding note, where the figure comes from and its regime, the CPA mark
/// and the legal basis. A result is ruled off and bold; the last one
/// ([isFinal]) is drawn in the primary color. The amount is shown as sent:
/// the operator carries the sign and nothing is recomputed.
class CobaltoStepLine extends StatelessWidget {
  /// The line of one step.
  const new({
    required this.operator,
    required this.concept,
    required this.amountCents,
    required this.legalBasis,
    this.isResult = false,
    this.isRounding = false,
    this.rate,
    this.sourceLabel,
    this.regimeLabel,
    this.needsCpaReview = false,
    this.dependsOnMissingInputs = false,
    this.isFinal = false,
    super.key,
  });

  /// The operator in front of the figure.
  final EquationOperator operator;

  /// The server's step, in words.
  final String concept;

  /// The server's figure, in centavos.
  final int amountCents;

  /// The legal basis of the step.
  final List<Citation> legalBasis;

  /// Whether the step is a result (ruled off, bold).
  final bool isResult;

  /// Whether the step is a rounding adjustment (muted, explained).
  final bool isRounding;

  /// The rate of a multiplication; none when `null`.
  final String? rate;

  /// Where the figure comes from, in words; none when `null`.
  final String? sourceLabel;

  /// The regime the figure belongs to ("Régimen 612"); none when `null`.
  final String? regimeLabel;

  /// Whether the step applies a rule no CPA has validated yet.
  final bool needsCpaReview;

  /// Whether the figure depends on inputs the server reported missing.
  final bool dependsOnMissingInputs;

  /// Whether this is the final result.
  final bool isFinal;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.tokens.colors;
    final text = Theme.of(context).textTheme;
    final muted = text.bodyMedium?.copyWith(color: colors.muted);
    final rate = this.rate;
    final source = sourceLabel;
    final regime = regimeLabel;
    final style = switch ((isResult, isRounding)) {
      (true, _) => text.bodyLarge?.copyWith(
        fontWeight: FontWeight.w700,
        color: isFinal ? colors.primary : null,
      ),
      (_, true) => text.bodyLarge?.copyWith(color: colors.muted),
      _ => null,
    };
    final indent = MediaQuery.textScalerOf(context).scale(_operatorIndent);
    final hasChips = source != null || regime != null || needsCpaReview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isResult) const CobaltoResultRule(),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
          child: CobaltoEquationLine(
            operator: operator,
            label: concept,
            centavos: amountCents,
            style: style,
            isIncomplete: dependsOnMissingInputs,
          ),
        ),
        Padding(
          padding: EdgeInsetsDirectional.only(start: indent),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.xxs,
            children: [
              if (rate != null)
                Text(l10n.breakdownRate(formatRatePercent(rate)), style: muted),
              if (isRounding) Text(l10n.breakdownRoundingHelp, style: muted),
              if (hasChips)
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xxs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (source != null)
                      StatusChip(label: source, color: colors.muted),
                    if (regime != null)
                      StatusChip(label: regime, color: colors.muted),
                    if (needsCpaReview) const CpaReviewMark(),
                  ],
                ),
              if (legalBasis.isNotEmpty)
                CitationDisclosure(citations: legalBasis),
            ],
          ),
        ),
      ],
    );
  }
}
