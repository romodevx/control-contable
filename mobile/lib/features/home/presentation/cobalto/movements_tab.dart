import 'dart:async';

import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/features/home/presentation/cobalto/capture_sheet.dart';
import 'package:control_contable/features/home/presentation/cobalto/tab_message.dart';
import 'package:control_contable/features/movements/presentation/movements_screen.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The Movimientos tab (PLAN-redesign-cobalto RD-4): the merged income and
/// expense list ([MovementsScreen]) of the lists whose module is on; a
/// message when neither is.
class MovementsTab extends ConsumerWidget {
  /// Creates the tab.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final incomes = ref.useFlag(AppModule.incomes);
    final expenses = ref.useFlag(AppModule.expenses);
    if (!incomes && !expenses) {
      final l10n = AppLocalizations.of(context);
      return TabMessage(
        title: l10n.cobaltoNavMovements,
        message: l10n.cobaltoMovementsEmpty,
      );
    }
    return MovementsScreen(
      showIncomes: incomes,
      showExpenses: expenses,
      onCapture: () => unawaited(showCaptureSheet(context)),
    );
  }
}
