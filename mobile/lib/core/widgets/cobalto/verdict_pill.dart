import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:flutter/material.dart';

/// Alpha of the pill's tint over the card surface.
const double _tintAlpha = 0.12;

/// A verdict on a tinted pill (Capturar and DetalleGasto "¿Es deducible?"):
/// [icon] and [label] in [color], so the color is never the only signal.
/// Read as its [label]; a [liveRegion] pill is announced when it appears.
class CobaltoVerdictPill extends StatelessWidget {
  /// The pill of [label].
  const new({
    required this.label,
    required this.icon,
    required this.color,
    this.liveRegion = false,
    super.key,
  });

  /// The verdict, as shown and read.
  final String label;

  /// The verdict's icon.
  final IconData icon;

  /// Foreground; the background is its tint.
  final Color color;

  /// Whether screen readers announce it when it appears.
  final bool liveRegion;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Semantics(
      container: true,
      liveRegion: liveRegion,
      label: label,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color.withValues(alpha: _tintAlpha),
          borderRadius: BorderRadius.circular(tokens.radii.control),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xxs,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpacing.xxs,
            children: [
              Icon(icon, size: AppSpacing.md, color: color),
              Flexible(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelLarge
                      ?.copyWith(color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
