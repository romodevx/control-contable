import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/features/expenses/presentation/expenses_screen.dart';
import 'package:control_contable/features/home/presentation/cobalto/tab_message.dart';
import 'package:control_contable/features/incomes/presentation/incomes_screen.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The Movimientos tab (RD-2.1 placeholder until RD-4): the existing income
/// and expense lists under one tab bar, each while its module is on (just
/// the one list when only one is).
class MovementsTab extends ConsumerWidget {
  /// Creates the tab.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final lists = [
      if (ref.useFlag(AppModule.incomes))
        (label: l10n.navIncome, screen: const IncomesScreen()),
      if (ref.useFlag(AppModule.expenses))
        (label: l10n.navExpenses, screen: const ExpensesScreen()),
    ];
    return switch (lists) {
      [] => TabMessage(
        title: l10n.cobaltoNavMovements,
        message: l10n.cobaltoMovementsEmpty,
      ),
      [final only] => only.screen,
      _ => DefaultTabController(
        key: ValueKey(lists.length),
        length: lists.length,
        child: Scaffold(
          appBar: AppBar(
            title: Text(l10n.cobaltoNavMovements),
            bottom: TabBar(tabs: [for (final l in lists) Tab(text: l.label)]),
          ),
          // The lists swipe between months; tabs change by tapping only.
          body: TabBarView(
            physics: const NeverScrollableScrollPhysics(),
            children: [for (final l in lists) l.screen],
          ),
        ),
      ),
    };
  }
}
