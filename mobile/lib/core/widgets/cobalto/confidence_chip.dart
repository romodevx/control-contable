import 'package:control_contable/core/theme/app_colors.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/text_weight.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Icon size at text ×1; it grows with the text.
const double _iconSize = 14;

/// The score bands of [ConfidenceLevel.fromScore]. They belong to whoever
/// produces the score (the AI contract), so the widget never assumes them.
@immutable
class ConfidenceThresholds {
  /// A score ≥ [high] is high; ≥ [medium] (and below [high]) is medium.
  const new({required this.high, required this.medium})
    : assert(medium <= high, 'medium cannot exceed high');

  /// Lowest score read as high.
  final double high;

  /// Lowest score read as medium.
  final double medium;
}

/// How sure the AI is of a value it read (Escaneando artboard).
enum ConfidenceLevel {
  /// "Alta".
  high,

  /// "Media".
  medium,

  /// "Baja": the user should check it.
  low;

  /// The level of [score] under the caller's [thresholds].
  static ConfidenceLevel fromScore(
    double score,
    ConfidenceThresholds thresholds,
  ) {
    if (score >= thresholds.high) return high;
    if (score >= thresholds.medium) return medium;
    return low;
  }
}

/// A chip telling how confident the AI is of one value (PLAN-redesign-
/// cobalto RD-1.4): "Alta", "Media" or "Baja", each with its own icon and
/// color, so the color is never the only signal. Screen readers hear
/// "Confianza alta". A label, not a control.
class CobaltoConfidenceChip extends StatelessWidget {
  /// The chip for [level].
  const new({required this.level, super.key});

  /// The confidence shown.
  final ConfidenceLevel level;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final l10n = AppLocalizations.of(context);
    final (:shown, :spoken, :icon, :color) = _look(l10n, tokens.colors);
    return Semantics(
      label: spoken,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.colors.surface,
          border: Border.all(color: color),
          borderRadius: BorderRadius.circular(tokens.radii.button),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xs,
            vertical: AppSpacing.xxs / 2,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: MediaQuery.textScalerOf(context).scale(_iconSize),
                color: color,
              ),
              const SizedBox(width: AppSpacing.xxs),
              Text(
                shown,
                style: Theme.of(context).textTheme.labelSmall
                    ?.weighted(FontWeight.w600, tokens.typography)
                    .copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }

  ({String shown, String spoken, IconData icon, Color color}) _look(
    AppLocalizations l10n,
    AppColors colors,
  ) => switch (level) {
    ConfidenceLevel.high => (
      shown: l10n.cobaltoConfidenceHigh,
      spoken: l10n.cobaltoConfidenceHighSpoken,
      icon: Icons.check,
      color: colors.income,
    ),
    ConfidenceLevel.medium => (
      shown: l10n.cobaltoConfidenceMedium,
      spoken: l10n.cobaltoConfidenceMediumSpoken,
      icon: Icons.remove,
      color: colors.withholdings,
    ),
    ConfidenceLevel.low => (
      shown: l10n.cobaltoConfidenceLow,
      spoken: l10n.cobaltoConfidenceLowSpoken,
      icon: Icons.priority_high,
      color: colors.error,
    ),
  };
}
