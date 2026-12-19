import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Size of the empty state's icon.
const double _iconSize = 24;

/// Diameter of the tinted disc behind it.
const double _iconDisc = 44;

/// Cobalto Inicio with no records yet (PLAN-redesign-cobalto RD-3.5,
/// MODULE-dashboard §2.7): a light card instead of a big $0.00 hero; the
/// quick actions follow it.
class InicioEmpty extends StatelessWidget {
  /// Creates the empty state.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      key: const ValueKey('inicio-empty'),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(tokens.radii.card),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpacing.xs,
          children: [
            ExcludeSemantics(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.legendBg,
                  shape: BoxShape.circle,
                ),
                child: SizedBox.square(
                  dimension: _iconDisc,
                  child: Icon(
                    Icons.receipt_long_outlined,
                    size: _iconSize,
                    color: colors.legendText,
                  ),
                ),
              ),
            ),
            Semantics(
              header: true,
              child: Text(l10n.cobaltoHomeEmptyTitle, style: text.titleMedium),
            ),
            Text(
              l10n.cobaltoHomeEmptyBody,
              style: text.bodyMedium?.copyWith(color: colors.muted),
            ),
          ],
        ),
      ),
    );
  }
}
