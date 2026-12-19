import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/text_weight.dart';
import 'package:control_contable/features/dashboard/presentation/quick_actions.dart';
import 'package:control_contable/features/expenses/expenses_routes.dart';
import 'package:control_contable/features/incomes/incomes_routes.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Height of a quick action tile (artboard Inicio: 56 px, over the 48 dp
/// target).
const double _tileHeight = 56;

/// Side of the tinted square behind a tile's icon.
const double _iconBox = 34;

/// Size of a tile's icon.
const double _iconSize = 20;

/// Opacity of the income tint behind the income icon.
const double _incomeTint = 0.12;

/// Cobalto Inicio's quick actions (PLAN-redesign-cobalto RD-3.5): two
/// tiles side by side. The first scans a receipt with `module_aiassist`
/// (it opens the expense form, where the scan lives, as the Capturar sheet
/// does) or adds an expense without it; the second adds an income. Each is
/// behind its module's flag and behaves as [QuickActions]: a read-only
/// user gets the paywall, and [onReturn] runs when the user comes back.
class InicioQuickActions extends ConsumerWidget {
  /// The actions; [readOnly] opens the paywall instead.
  const new({required this.readOnly, required this.onReturn, super.key});

  /// Whether the user can only read.
  final bool readOnly;

  /// Inicio reloads.
  final VoidCallback onReturn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final colors = context.tokens.colors;
    final expenses = ref.useFlag(AppModule.expenses);
    final scan = expenses && ref.useFlag(AppModule.aiAssist);
    void open(String location) => openQuickAction(
      context,
      location,
      readOnly: readOnly,
      onReturn: onReturn,
    );
    final tiles = [
      if (expenses)
        _Tile(
          icon: scan
              ? Icons.document_scanner_outlined
              : Icons.receipt_long_outlined,
          label: scan ? l10n.cobaltoCaptureScan : l10n.cobaltoHomeQuickExpense,
          iconColor: colors.legendText,
          iconBg: colors.legendBg,
          onTap: () => open(ExpensesRoutes.create),
        ),
      if (ref.useFlag(AppModule.incomes))
        _Tile(
          icon: Icons.add,
          label: l10n.cobaltoHomeQuickIncome,
          iconColor: colors.income,
          iconBg: colors.income.withValues(alpha: _incomeTint),
          onTap: () => open(IncomesRoutes.create),
        ),
    ];
    if (tiles.isEmpty) return const SizedBox.shrink();
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.sm,
        children: [for (final tile in tiles) Expanded(child: tile)],
      ),
    );
  }
}

/// One action: a tinted icon and its name, read as one button.
class _Tile extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.iconColor,
    required this.iconBg,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color iconColor;
  final Color iconBg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radii.card),
          side: BorderSide(color: colors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _tileHeight),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                spacing: AppSpacing.sm,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: iconBg,
                      borderRadius: BorderRadius.circular(tokens.radii.control),
                    ),
                    child: SizedBox.square(
                      dimension: _iconBox,
                      child: Icon(icon, size: _iconSize, color: iconColor),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.weighted(FontWeight.w600, tokens.typography),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
