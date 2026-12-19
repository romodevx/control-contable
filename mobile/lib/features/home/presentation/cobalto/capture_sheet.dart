import 'dart:async';

import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/ai_badge.dart';
import 'package:control_contable/features/expenses/expenses_routes.dart';
import 'package:control_contable/features/incomes/incomes_routes.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Size of an option's icon.
const double _iconSize = 24;

/// Diameter of the tinted disc behind an option's icon.
const double _iconDisc = 44;

/// Opens the Capturar action sheet over the current screen.
Future<void> showCaptureSheet(BuildContext context) => showModalBottomSheet(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) => const CaptureSheet(),
);

/// The Capturar action sheet (PLAN-redesign-cobalto RD-2.2): Gasto, Ingreso
/// and, with `module_aiassist` on, Escanear comprobante. Each option opens
/// the existing capture form; an option whose module is off is not offered.
///
/// The scan opens the expense form, where the scan action lives (AI-2.4);
/// RD-6.3 gives it its own screen.
class CaptureSheet extends ConsumerWidget {
  /// Creates the sheet.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final expenses = ref.useFlag(AppModule.expenses);
    final scan = expenses && ref.useFlag(AppModule.aiAssist);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          0,
          AppSpacing.gutter,
          AppSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.xs,
          children: [
            Semantics(
              header: true,
              child: Text(
                l10n.cobaltoCaptureTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: AppSpacing.xxs),
            if (expenses)
              _Option(
                icon: Icons.receipt_long_outlined,
                label: l10n.cobaltoCaptureExpense,
                hint: l10n.cobaltoCaptureExpenseHint,
                location: ExpensesRoutes.create,
              ),
            if (ref.useFlag(AppModule.incomes))
              _Option(
                icon: Icons.payments_outlined,
                label: l10n.cobaltoCaptureIncome,
                hint: l10n.cobaltoCaptureIncomeHint,
                location: IncomesRoutes.create,
              ),
            if (scan)
              _Option(
                icon: Icons.document_scanner_outlined,
                label: l10n.cobaltoCaptureScan,
                hint: l10n.cobaltoCaptureScanHint,
                location: ExpensesRoutes.create,
                isAi: true,
              ),
          ],
        ),
      ),
    );
  }
}

/// One option: an icon, its name and a hint, read as one button.
class _Option extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.hint,
    required this.location,
    this.isAi = false,
  });

  final IconData icon;
  final String label;
  final String hint;
  final String location;
  final bool isAi;

  /// Closes the sheet, then opens [location] over the current screen.
  void _open(BuildContext context) {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    unawaited(router.push<void>(location));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: '$label. $hint',
      onTap: () => _open(context),
      excludeSemantics: true,
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radii.card),
          side: BorderSide(color: colors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _open(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSizes.minTarget),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Row(
                spacing: AppSpacing.sm,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.legendBg,
                      shape: BoxShape.circle,
                    ),
                    child: SizedBox.square(
                      dimension: _iconDisc,
                      child: Icon(
                        icon,
                        size: _iconSize,
                        color: colors.legendText,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppSpacing.xxs / 2,
                      children: [
                        Wrap(
                          spacing: AppSpacing.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(label, style: text.titleMedium),
                            if (isAi) const CobaltoAiBadge(),
                          ],
                        ),
                        Text(
                          hint,
                          style: text.bodySmall?.copyWith(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: colors.muted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
