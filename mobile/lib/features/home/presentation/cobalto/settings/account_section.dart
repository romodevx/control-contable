import 'dart:async';

import 'package:control_contable/api/generated/models/access_level.dart';
import 'package:control_contable/api/generated/models/access_summary.dart';
import 'package:control_contable/core/access/read_only_access.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/core/widgets/cobalto/nav_row.dart';
import 'package:control_contable/core/widgets/cobalto/section_card.dart';
import 'package:control_contable/features/ai_assist/application/ai_quota.dart';
import 'package:control_contable/features/auth/application/legal_documents.dart';
import 'package:control_contable/features/auth/application/profile.dart';
import 'package:control_contable/features/auth/presentation/legal_document_link.dart';
import 'package:control_contable/features/reminders/reminders_routes.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Ajustes' "Cuenta" card: the plan status (read-only: plans are M7, so
/// no "Ver planes"), Recordatorios, the AI use (read-only: no per-user
/// switch exists, §6) and the privacy notice. Each row shows while its
/// module is on and its data has loaded; no card when none shows.
class SettingsAccountSection extends ConsumerWidget {
  /// Creates the section.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final auth = ref.useFlag(AppModule.auth);
    final plan = auth ? _planStatus(ref, l10n) : null;
    final quota = ref.useFlag(AppModule.aiAssist)
        ? ref.watch(aiQuotaProvider).value
        : null;
    final privacy = auth
        ? ref.watch(legalDocumentsProvider).value?.privacyNotice
        : null;
    final rows = [
      if (plan != null)
        CobaltoNavRow(title: l10n.cobaltoSettingsPlan, subtitle: plan),
      if (ref.useFlag(AppModule.reminders))
        CobaltoNavRow(
          title: l10n.remindersTitle,
          subtitle: l10n.cobaltoSettingsRemindersHint,
          onTap: () => unawaited(context.push<void>(RemindersRoutes.settings)),
        ),
      if (quota != null)
        CobaltoNavRow(
          title: l10n.cobaltoSettingsAi,
          subtitle: l10n.cobaltoSettingsAiQuota(
            quota.scans.used,
            quota.scans.limit,
          ),
        ),
      if (privacy != null)
        CobaltoNavRow(
          title: l10n.cobaltoSettingsPrivacy,
          onTap: () => unawaited(openLegalDocument(context, ref, privacy)),
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return CobaltoSectionCard(
      title: l10n.cobaltoSettingsAccountSection,
      children: rows,
    );
  }

  /// The plan status from `GET /v1/me` (the server's clock); a write the
  /// server refused as read-only wins over it.
  static String? _planStatus(WidgetRef ref, AppLocalizations l10n) {
    if (ref.watch(readOnlyAccessProvider)) return l10n.cobaltoPlanReadOnly;
    final access = ref.watch(profileProvider).value?.access;
    return access == null ? null : planStatusText(access, l10n);
  }
}

/// The words of a plan status (Ajustes "Plan"); `null` for a level this
/// app does not know.
String? planStatusText(AccessSummary access, AppLocalizations l10n) =>
    switch (access.access) {
      AccessLevel.trial => switch (access.trialDaysLeft) {
        final days? => l10n.cobaltoPlanTrialDays(days),
        null => l10n.cobaltoPlanTrial,
      },
      AccessLevel.pro => l10n.cobaltoPlanPro,
      AccessLevel.comp => l10n.cobaltoPlanComp,
      AccessLevel.readOnly => l10n.cobaltoPlanReadOnly,
      AccessLevel.$unknown => null,
    };
