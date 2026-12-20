import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flag_gate.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/features/home/presentation/cobalto/settings/account_card.dart';
import 'package:control_contable/features/home/presentation/cobalto/settings/account_section.dart';
import 'package:control_contable/features/home/presentation/cobalto/settings/sign_out_row.dart';
import 'package:control_contable/features/home/presentation/cobalto/settings/taxpayers_section.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// The Ajustes tab (PLAN-redesign-cobalto RD-9.1), only in the Cobalto
/// shell: the account card (Mi cuenta), the taxpayers (each opens its
/// Contribuyentes page; *Registrar contribuyente*), the account facts
/// (plan status and AI use read-only, Recordatorios, the privacy notice)
/// and *Cerrar sesión*. Each part shows while its module is on.
///
/// With `module_subscriptions` the plan row opens Planes or, for a store
/// plan, *Administrar suscripción* (M7-5.4). The AI on/off switch is not built (§6); the giro ("Actividad")
/// lives on each taxpayer's Contribuyentes page (LG-2.5).
class SettingsTab extends StatelessWidget {
  /// Creates the tab.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.xl,
          ),
          // A few short cards: built eagerly, so all are in the semantics
          // tree.
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
                child: Semantics(
                  header: true,
                  child: Text(
                    l10n.cobaltoNavSettings,
                    style: Theme.of(context).textTheme.headlineLarge,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              const FlagGate(
                module: AppModule.auth,
                child: SettingsAccountCard(),
              ),
              const FlagGate(
                module: AppModule.taxpayers,
                child: SettingsTaxpayersSection(),
              ),
              const SettingsAccountSection(),
              const SizedBox(height: AppSpacing.lg),
              const FlagGate(
                module: AppModule.auth,
                child: SettingsSignOutRow(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
