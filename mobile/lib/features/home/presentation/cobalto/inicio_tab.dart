import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flag_gate.dart';
import 'package:control_contable/features/dashboard/presentation/cobalto/inicio_dashboard.dart';
import 'package:control_contable/features/home/presentation/home_screen.dart';
import 'package:control_contable/features/taxpayers/presentation/cobalto_taxpayer_header.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// The Cobalto Inicio tab (PLAN-redesign-cobalto RD-3): the taxpayer
/// header over the month's dashboard. Without `module_dashboard` it keeps
/// the previous home ([HomeScreen]), as the old router does.
class InicioTab extends StatelessWidget {
  /// Creates the tab.
  const new({super.key});

  @override
  Widget build(BuildContext context) => const FlagGate(
    module: AppModule.dashboard,
    fallback: HomeScreen(),
    child: Scaffold(
      body: SafeArea(
        bottom: false,
        child: InicioDashboard(
          header: CobaltoTaxpayerHeader(fallback: _Title()),
        ),
      ),
    ),
  );
}

/// The tab's name, when there is no taxpayer to switch.
class _Title extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      AppLocalizations.of(context).cobaltoNavHome,
      style: Theme.of(context).textTheme.titleLarge,
    ),
  );
}
