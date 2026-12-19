import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flag_gate.dart';
import 'package:control_contable/features/annual/presentation/annual_entry_button.dart';
import 'package:control_contable/features/history/presentation/history_screen.dart';
import 'package:control_contable/features/home/presentation/cobalto/tab_message.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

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
