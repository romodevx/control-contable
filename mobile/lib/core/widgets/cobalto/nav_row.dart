import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/text_weight.dart';
import 'package:flutter/material.dart';

/// Minimum row height (Ajustes artboard), above the 44 px target.
const double _minHeight = 58;

/// A row of a Cobalto settings card (Ajustes "Plan", "Aviso de
/// privacidad"): [title], an optional [subtitle] and [badge], and, when
/// [onTap] is given, a chevron; the whole row is one control then.
///
/// Without [onTap] it is a read-only fact (the plan status), heard as one
/// phrase. The text wraps under large text scales instead of clipping.
class CobaltoNavRow extends StatelessWidget {
  /// A row reading [title].
  const new({
    required this.title,
    this.subtitle,
    this.badge,
    this.onTap,
    super.key,
  });

  /// What the row is ("Recordatorios").
  final String title;

  /// Its detail ("Usaste 3 de 10 escaneos"); none when `null`.
  final String? subtitle;

  /// A short mark at the end ("Activo"); none when `null`.
  final Widget? badge;

  /// Opens what the row names; `null` makes it read-only.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final subtitle = this.subtitle;
    final onTap = this.onTap;
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _minHeight),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        child: Row(
          spacing: AppSpacing.sm,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.bodyLarge?.weighted(
                      FontWeight.w600,
                      tokens.typography,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: tokens.colors.muted,
                      ),
                    ),
                ],
              ),
            ),
            ?badge,
            if (onTap != null)
              Icon(Icons.chevron_right, color: tokens.colors.muted),
          ],
        ),
      ),
    );
    if (onTap == null) return MergeSemantics(child: content);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(onTap: onTap, child: content),
      ),
    );
  }
}

/// A small tinted mark beside a row's title ("Activo"). It is text, so the
/// state never rests on color alone.
class CobaltoBadge extends StatelessWidget {
  /// A badge reading [label].
  const new(this.label, {super.key});

  /// The mark's words.
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(AppSpacing.sm),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.xxs / 2,
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: scheme.onPrimaryContainer,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
