import 'dart:async';

import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flag_gate.dart';
import 'package:control_contable/features/auth/application/sign_out.dart';
import 'package:control_contable/features/auth/auth_routes.dart';
import 'package:control_contable/features/reminders/reminders_routes.dart';
import 'package:control_contable/features/taxpayers/application/active_taxpayer.dart';
import 'package:control_contable/features/taxpayers/taxpayers_routes.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// The Ajustes tab (RD-2.1 placeholder until RD-9): what Home's app bar
/// offers today as rows (Mi cuenta, the active taxpayer, Recordatorios,
/// Cerrar sesión), each while its module is on. Rows open the existing
/// screens over the shell.
class SettingsTab extends StatelessWidget {
  /// Creates the tab.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.cobaltoNavSettings)),
      body: ListView(
        children: [
          FlagGate(
            module: AppModule.auth,
            child: _OpenRow(
              icon: Icons.account_circle_outlined,
              label: l10n.accountTitle,
              location: AuthRoutes.profile,
            ),
          ),
          const FlagGate(module: AppModule.taxpayers, child: _TaxpayerRow()),
          FlagGate(
            module: AppModule.reminders,
            child: _OpenRow(
              icon: Icons.notifications_outlined,
              label: l10n.remindersTitle,
              location: RemindersRoutes.settings,
            ),
          ),
          const FlagGate(module: AppModule.auth, child: _SignOutRow()),
        ],
      ),
    );
  }
}

/// A row that opens [location] over the shell.
class _OpenRow extends StatelessWidget {
  const new({required this.icon, required this.label, required this.location});

  final IconData icon;
  final String label;
  final String location;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(label),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => unawaited(context.push<void>(location)),
  );
}

/// The active taxpayer's settings; absent while there is none.
class _TaxpayerRow extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final taxpayer = ref.watch(activeTaxpayerProvider).value;
    if (taxpayer == null) return const SizedBox.shrink();
    return _OpenRow(
      icon: Icons.badge_outlined,
      label: AppLocalizations.of(context).cobaltoSettingsTaxpayer,
      location: TaxpayersRoutes.settings(taxpayer.id),
    );
  }
}

/// *Cerrar sesión*, at once and reversible, like Home's `SignOutButton`:
/// repeat taps while it runs are ignored.
class _SignOutRow extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_SignOutRow> createState() => _SignOutRowState();
}

class _SignOutRowState extends ConsumerState<_SignOutRow> {
  bool _isSigningOut = false;

  Future<void> _signOut() async {
    if (_isSigningOut) return;
    setState(() => _isSigningOut = true);
    try {
      await ref.read(signOutProvider).call();
    } finally {
      if (mounted) setState(() => _isSigningOut = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.logout),
    title: Text(AppLocalizations.of(context).authSignOut),
    enabled: !_isSigningOut,
    onTap: () => unawaited(_signOut()),
  );
}
