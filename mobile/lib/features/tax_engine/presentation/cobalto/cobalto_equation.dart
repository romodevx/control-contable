import 'package:control_contable/api/generated/models/tax_result.dart';
import 'package:control_contable/api/generated/models/tax_result_outcome.dart';
import 'package:control_contable/api/generated/models/taxpayer_iva_components.dart';
import 'package:control_contable/core/forms/money.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/features/tax_engine/domain/iva.dart';
import 'package:control_contable/features/tax_engine/domain/money_format.dart';
import 'package:control_contable/features/tax_engine/presentation/money_row.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Width of the operator column of a Cobalto equation (artboard: 16 px).
const double _operatorWidth = 16;

/// Thickness of the rule above an equation's result (artboard: 2 px).
const double cobaltoResultRuleThickness = 2;

/// The month's IVA, line by line, from the server (Inicio "Este mes",
/// DetalleEstimado "IVA"): *IVA que cobraste − IVA que pagaste
/// (− retenido) (− definitivo) = IVA a pagar | a favor*, and the note that
/// explains it.
///
/// Every figure is a server field: the lines are
/// `estimate.totals.iva_components` and the result is `estimate.totals.iva`.
/// Nothing is added, subtracted or derived here (ADR-0002 amendment 3), so
/// lines that do not reconcile still show the server's result. An
/// [isIncomplete] estimate marks the result "(incompleto)" and adds a note.
class CobaltoIvaEquation extends StatelessWidget {
  /// The equation of [components] ending in the server's [iva].
  const new({
    required this.components,
    required this.iva,
    required this.isIncomplete,
    super.key,
  });

  /// The taxpayer-level IVA components.
  final TaxpayerIvaComponents components;

  /// The taxpayer-level IVA result.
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
              CobaltoEquationLine(
                label: l10n.cobaltoIvaEquationCharged,
                centavos: components.chargedCollectedCents,
              ),
              CobaltoEquationLine(
                operator: EquationOperator.less,
                label: l10n.cobaltoIvaEquationCreditable,
                centavos: components.creditablePaidCents,
              ),
              if (withheld > 0)
                CobaltoEquationLine(
                  operator: EquationOperator.less,
                  label: l10n.cobaltoIvaEquationWithheld,
                  centavos: withheld,
                ),
              if (excluded > 0)
                CobaltoEquationLine(
                  operator: EquationOperator.less,
                  label: l10n.cobaltoIvaEquationExcluded,
                  centavos: excluded,
                ),
              const CobaltoResultRule(),
              // As the hero: a saldo a favor shows its absolute amount.
              CobaltoEquationLine(
                operator: EquationOperator.equals,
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

/// The rule drawn above an equation's result.
class CobaltoResultRule extends StatelessWidget {
  /// Creates the rule.
  const new({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
    child: Divider(
      height: cobaltoResultRuleThickness,
      thickness: cobaltoResultRuleThickness,
      color: context.tokens.colors.text,
    ),
  );
}

/// The operator in front of an equation line.
enum EquationOperator {
  /// None: the first figure.
  none,

  /// Plus.
  plus,

  /// Minus.
  less,

  /// Times.
  times,

  /// Equals: a result.
  equals,
}

/// One line of a Cobalto equation: its [operator], then [label] and
/// [centavos] in a [MoneyRow], read as one phrase ("menos IVA que pagaste
/// en gastos: 1,974 pesos con 40 centavos"). [centavos] is shown as the
/// server sends it; the operator carries the sign.
class CobaltoEquationLine extends StatelessWidget {
  /// A line reading [label] and [centavos] after [operator].
  const new({
    required this.label,
    required this.centavos,
    this.operator = EquationOperator.none,
    this.style,
    this.isIncomplete = false,
    super.key,
  });

  /// What the figure is.
  final String label;

  /// The server's figure in centavos.
  final int centavos;

  /// The operator in front.
  final EquationOperator operator;

  /// The label and amount style; the body style when `null`.
  final TextStyle? style;

  /// Whether the figure depends on missing inputs ("(incompleto)").
  final bool isIncomplete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.tokens.colors;
    final shownLabel = isIncomplete
        ? l10n.estimateIncompleteAmount(label)
        : label;
    final phrase = '$shownLabel: ${spokenMoney(centavos)}';
    final spoken = switch (operator) {
      EquationOperator.none => phrase,
      EquationOperator.plus => l10n.cobaltoEquationPlus(phrase),
      EquationOperator.less => l10n.cobaltoIvaEquationLess(phrase),
      EquationOperator.times => l10n.cobaltoEquationTimes(phrase),
      EquationOperator.equals => l10n.cobaltoIvaEquationEquals(phrase),
    };
    final glyph = switch (operator) {
      EquationOperator.none => '',
      EquationOperator.plus => '+',
      EquationOperator.less => minusSign,
      EquationOperator.times => '×',
      EquationOperator.equals => '=',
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
              isIncomplete: isIncomplete,
            ),
          ),
        ],
      ),
    );
  }
}
