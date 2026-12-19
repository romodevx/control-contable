import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/text_weight.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Opacity of the white wash behind the badge on the hero (artboard).
const double _heroWashOpacity = 0.14;

/// Sparkle icon size at text ×1; it grows with the text.
const double _iconSize = 12;

/// The "IA" pill marking what the AI filled (Capturar artboard,
/// PLAN-redesign-cobalto RD-1.4). A label, not a control.
///
/// On a surface it uses the legend's tinted pair; [onHero] draws it on the
/// deep-cobalt hero instead. Screen readers hear "Llenado con IA", not the
/// bare abbreviation.
class CobaltoAiBadge extends StatelessWidget {
  /// The badge for a surface, or for the hero when [onHero].
  const new({this.onHero = false, super.key});

  /// Whether it sits on the hero (deep cobalt) rather than a surface.
  final bool onHero;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final l10n = AppLocalizations.of(context);
    final foreground = onHero ? colors.heroText : colors.legendText;
    final background = onHero
        ? colors.heroText.withValues(alpha: _heroWashOpacity)
        : colors.legendBg;
    return Semantics(
      label: l10n.cobaltoAiBadgeSpoken,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: background,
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
                Icons.auto_awesome,
                size: MediaQuery.textScalerOf(context).scale(_iconSize),
                color: foreground,
              ),
              const SizedBox(width: AppSpacing.xxs),
              Text(
                l10n.cobaltoAiBadge,
                style: Theme.of(context).textTheme.labelSmall
                    ?.weighted(FontWeight.w600, tokens.typography)
                    .copyWith(color: foreground),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
