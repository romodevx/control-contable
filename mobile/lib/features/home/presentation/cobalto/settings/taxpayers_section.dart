import 'dart:async';

import 'package:control_contable/api/generated/models/taxpayer.dart';
import 'package:control_contable/core/widgets/cobalto/nav_row.dart';
import 'package:control_contable/core/widgets/cobalto/section_card.dart';
import 'package:control_contable/features/taxpayers/application/active_taxpayer.dart';
import 'package:control_contable/features/taxpayers/application/taxpayer_list.dart';
import 'package:control_contable/features/taxpayers/taxpayers_routes.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Ajustes' "Contribuyentes" card: one row per taxpayer (its regime in
/// effect, "Activo" on the one the app shows, "Archivado" when archived),
/// each opening its Contribuyentes page, then *Registrar contribuyente*.
/// Nothing while the list has not loaded.
class SettingsTaxpayersSection extends ConsumerWidget {
  /// Creates the section.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final taxpayers = ref.watch(taxpayersProvider).value;
    if (taxpayers == null) return const SizedBox.shrink();
    final activeId = ref.watch(activeTaxpayerProvider).value?.id;
    void open(String location) => unawaited(context.push<void>(location));
    return CobaltoSectionCard(
      title: l10n.cobaltoSettingsTaxpayers,
      children: [
        for (final taxpayer in taxpayers)
          CobaltoNavRow(
            title: taxpayer.displayName,
            subtitle: _regimeLine(taxpayer, l10n),
            badge: switch (taxpayer) {
              _ when taxpayer.archivedAt != null => CobaltoBadge(
                l10n.cobaltoSettingsArchived,
              ),
              _ when taxpayer.id == activeId => CobaltoBadge(
                l10n.cobaltoSettingsActive,
              ),
              _ => null,
            },
            onTap: () => open(TaxpayersRoutes.settings(taxpayer.id)),
          ),
        CobaltoNavRow(
          title: l10n.homeAddTaxpayer,
          onTap: () => open(TaxpayersRoutes.onboarding),
        ),
      ],
    );
  }

  /// "612 · Actividades empresariales…" for the first regime in effect.
  static String _regimeLine(Taxpayer taxpayer, AppLocalizations l10n) {
    final held = taxpayer.regimes.where((r) => r.endPeriod == null);
    if (held.firstOrNull case final regime?) {
      return '${regime.regimeCode} · ${regime.name}';
    }
    return l10n.cobaltoSettingsNoRegime;
  }
}
