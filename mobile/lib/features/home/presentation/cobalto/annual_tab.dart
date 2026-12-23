import 'package:flutter/material.dart';
import 'package:kontla/core/flags/app_module.dart';
import 'package:kontla/core/flags/flag_gate.dart';
import 'package:kontla/features/annual/presentation/annual_entry_button.dart';
import 'package:kontla/features/history/presentation/history_screen.dart';
import 'package:kontla/features/home/presentation/cobalto/tab_message.dart';
import 'package:kontla/l10n/app_localizations.dart';

/// The Anual tab (RD-8.1): History as the Cobalto Anual screen (month
/// bars, year total and the annual return card), while `module_history`
/// is on; otherwise a message with the annual estimate's entry, while
/// `module_annual` is on.
class AnnualTab extends StatelessWidget {
  /// Creates the tab.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    const annualEntry = FlagGate(
      module: AppModule.annual,
      child: AnnualEntryButton(),
    );
    return FlagGate(
      module: AppModule.history,
      fallback: TabMessage(
        title: l10n.cobaltoNavAnnual,
        message: l10n.cobaltoAnnualEmpty,
        actions: const [annualEntry],
      ),
      child: const HistoryScreen(isTab: true),
    );
  }
}
