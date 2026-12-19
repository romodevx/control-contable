import 'dart:async';

import 'package:control_contable/api/generated/models/regime_estimate.dart';
import 'package:control_contable/api/generated/models/regime_estimate_status.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/features/tax_engine/domain/estimate_periods.dart';
import 'package:control_contable/features/tax_engine/presentation/missing_inputs_block.dart';
import 'package:control_contable/features/tax_engine/presentation/regime_amounts.dart';
import 'package:control_contable/features/tax_engine/presentation/regime_estimate_card.dart';
import 'package:control_contable/features/tax_engine/presentation/status_chip.dart';
import 'package:control_contable/features/tax_engine/tax_engine_routes.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// One regime of DetalleEstimado (PLAN-redesign-cobalto RD-7.1): the same
/// facts as `RegimeEstimateCard` on a Cobalto card. Its name and code,
/// its status, its server figures (marked "(incompleto)" when they depend
/// on missing inputs), what it does not estimate, what is missing (with
/// the way to the data) and the step-by-step breakdown. An informational
/// regime shows only its explanation (PRD US-X1).
class CobaltoRegimeCard extends StatelessWidget {
  /// The card of [regime] in [period] of [taxpayerId].
  const new({
    required this.regime,
    required this.taxpayerId,
    required this.period,
    super.key,
  });

  /// The regime estimate.
  final RegimeEstimate regime;

  /// Whose estimate it is.
  final String taxpayerId;

  /// The month (`YYYY-MM`) of the estimate.
  final String period;

  bool get _isInformational =>
      regime.status == RegimeEstimateStatus.informational ||
      regime.status == RegimeEstimateStatus.$unknown;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final isIncomplete = regime.status == RegimeEstimateStatus.incomplete;
    final explanation = regime.explanation;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radii.card),
        side: BorderSide(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.md,
          AppSpacing.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.xs,
          children: [
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xxs,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    l10n.estimateRegimeCode(regime.regimeCode),
                    style: text.titleMedium,
                  ),
                ),
                StatusChip.of(context, regime.status),
              ],
            ),
            Text(
              regime.regimeName,
              style: text.bodyMedium?.copyWith(color: colors.muted),
            ),
            if (regime.cpaReviewPending)
              Text(
                l10n.estimateCpaTopics(cpaTopicsText(l10n, regime.cpaTopics)),
                style: text.bodyMedium,
              ),
            if (explanation != null) Text(explanation, style: text.bodyMedium),
            if (isIncomplete)
              Text(l10n.estimateIncompleteFigures, style: text.titleSmall),
            if (!_isInformational) RegimeAmounts(regime: regime),
            if (isIncomplete && regime.missingInputs.isNotEmpty)
              MissingInputsBlock(
                missing: regime.missingInputs,
                location: TaxEngineRoutes.taxInputs(
                  taxpayerId,
                  regime.regimeCode,
                  fiscalYear: fiscalYearOf(period),
                  field: regime.missingInputs.first.key,
                ),
              ),
            if (!_isInformational)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: () => unawaited(
                    context.push<void>(
                      TaxEngineRoutes.breakdown(
                        taxpayerId,
                        period,
                        regime.regimeCode,
                      ),
                    ),
                  ),
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(Icons.chevron_right),
                  label: Text(l10n.cobaltoEstimateBreakdown),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
