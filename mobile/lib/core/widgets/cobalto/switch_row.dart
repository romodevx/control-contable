import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/text_weight.dart';
import 'package:flutter/material.dart';

/// Minimum row height (Ajustes artboard), above the 44 px target.
const double _minHeight = 58;

/// A settings row with a switch (Ajustes "Recordatorios", PLAN-redesign-
/// cobalto RD-1.4): [title], an optional [subtitle], and the switch.
///
/// The whole row is one toggle: tapping anywhere flips it, and screen
/// readers hear the title, the subtitle and the on/off state as one
/// control. A `null` [onChanged] disables it (read-only access).
class CobaltoSwitchRow extends StatelessWidget {
  /// A row toggling [value].
  const new({
    required this.title,
    required this.value,
    this.onChanged,
    this.subtitle,
    super.key,
  });

  /// What the switch turns on ("Recordatorios").
  final String title;

  /// What it does, or its current detail ("Te avisamos el día 10…").
  final String? subtitle;

  /// Whether it is on.
  final bool value;

  /// Called with the new value; `null` disables the row.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final subtitle = this.subtitle;
    final onChanged = this.onChanged;
    return MergeSemantics(
      child: InkWell(
        onTap: onChanged == null ? null : () => onChanged(!value),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _minHeight),
          child: Padding(
            padding: const EdgeInsets.only(
              left: AppSpacing.md,
              right: AppSpacing.xs,
              top: AppSpacing.xs,
              bottom: AppSpacing.xs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.bodyMedium?.weighted(
                          FontWeight.w600,
                          tokens.typography,
                        ),
                      ),
                      if (subtitle != null)
                        Text(subtitle, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Switch(value: value, onChanged: onChanged),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
