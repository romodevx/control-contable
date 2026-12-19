import 'package:control_contable/core/router/back_navigation.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/widgets/cobalto/page_header.dart';
import 'package:control_contable/core/widgets/cobalto/redesign_switch.dart';
import 'package:control_contable/core/widgets/load_status.dart';
import 'package:control_contable/features/reminders/application/reminder_settings.dart';
import 'package:control_contable/features/reminders/presentation/reminders_view.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Ajustes → Recordatorios (M9-10): the opt-in, the reminder details and
/// the next due dates. A page, not a dialog: it holds a list besides the
/// five settings (`ui-forms-and-modals`, field count and content).
///
/// With `module_redesign_cobalto` on it is Cobalto Recordatorios
/// (PLAN-redesign-cobalto RD-9.4): the same settings, autosaved as today,
/// in cards under a back header. The artboard's email channel and
/// "1/3/7 días antes" are not features (§7) and are not drawn.
class RemindersScreen extends ConsumerWidget {
  /// Creates the screen.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final cobalto = watchRedesign(ref);
    final body = switch (ref.watch(reminderSettingsProvider)) {
      AsyncData(:final value) => RemindersView(
        settings: value,
        cobalto: cobalto,
      ),
      AsyncError() => Padding(
        padding: const EdgeInsets.all(AppSpacing.gutter),
        child: LoadFailed(
          message: l10n.remindersLoadFailed,
          onRetry: () => ref.invalidate(reminderSettingsProvider),
        ),
      ),
      _ => Padding(
        padding: const EdgeInsets.all(AppSpacing.gutter),
        child: LoadStatus(message: l10n.remindersLoading, busy: true),
      ),
    };
    if (!cobalto) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.remindersTitle)),
        body: body,
      );
    }
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            CobaltoPageHeader(
              title: l10n.remindersTitle,
              action: CobaltoHeaderAction.back,
              onAction: () => popOrGo(context),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}
