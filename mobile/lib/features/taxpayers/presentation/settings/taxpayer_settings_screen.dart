import 'dart:async';

import 'package:control_contable/api/generated/models/taxpayer.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/core/forms/form_leave_guard.dart';
import 'package:control_contable/core/forms/form_notice.dart';
import 'package:control_contable/core/forms/unsaved_changes.dart';
import 'package:control_contable/core/router/back_navigation.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/widgets/cobalto/form_card.dart';
import 'package:control_contable/core/widgets/cobalto/page_header.dart';
import 'package:control_contable/core/widgets/cobalto/redesign_switch.dart';
import 'package:control_contable/core/widgets/cobalto/segmented_filter.dart';
import 'package:control_contable/core/widgets/load_status.dart';
import 'package:control_contable/features/taxpayers/application/taxpayer_list.dart';
import 'package:control_contable/features/taxpayers/presentation/settings/activity_section.dart';
import 'package:control_contable/features/taxpayers/presentation/settings/data_section.dart';
import 'package:control_contable/features/taxpayers/presentation/settings/manage_section.dart';
import 'package:control_contable/features/taxpayers/presentation/settings/regimes_section.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A taxpayer's settings (M2-10, US-T3, US-T3c): its data (rename, RFC
/// correction), its regimes (add, options, end) and archive or delete. Read
/// from the taxpayer list, which every write reloads.
///
/// With `module_redesign_cobalto` on it is Cobalto Contribuyentes
/// (PLAN-redesign-cobalto RD-9.3): a back header, one tab per taxpayer
/// when there are several (it opens on [taxpayerId]), and the same three
/// sections as cards. Leaving (back control, system back) or switching
/// tabs with a name or RFC typed but not saved asks first. With
/// `module_activity` on as well, an "Actividad" card shows the taxpayer's
/// SAT activity (LG-2.5); a pick not saved yet asks first too.
class TaxpayerSettingsScreen extends ConsumerStatefulWidget {
  /// The settings of the taxpayer [taxpayerId].
  const new({required this.taxpayerId, super.key});

  /// The taxpayer's id (from the location).
  final String taxpayerId;

  @override
  ConsumerState<TaxpayerSettingsScreen> createState() =>
      _TaxpayerSettingsScreenState();
}

class _TaxpayerSettingsScreenState
    extends ConsumerState<TaxpayerSettingsScreen> {
  final UnsavedChanges _changes = UnsavedChanges();
  late String _shownId = widget.taxpayerId;
  bool _isLeaving = false;

  /// Whether unsaved changes may be dropped: `true` when there are none
  /// or the user agrees.
  Future<bool> _mayDrop() async =>
      !_changes.isDirty ||
      await confirmDiscardRecord(
        context,
        title: AppLocalizations.of(context).cobaltoDiscardChangesTitle,
      );

  Future<void> _requestLeave() async {
    if (!await _mayDrop() || _isLeaving || !mounted) return;
    _isLeaving = true;
    popOrGo(context);
  }

  Future<void> _show(String taxpayerId) async {
    if (taxpayerId == _shownId || !await _mayDrop() || !mounted) return;
    setState(() => _shownId = taxpayerId);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cobalto = watchRedesign(ref);
    final activity = cobalto && ref.useFlag(AppModule.activity);
    final list = ref.watch(taxpayersProvider);
    final shownId = cobalto ? _shownId : widget.taxpayerId;
    final body = switch (list) {
      AsyncData(:final value) => switch (_find(value, shownId)) {
        final taxpayer? => _Sections(
          key: ValueKey(taxpayer.id),
          taxpayer: taxpayer,
          cobalto: cobalto,
          activity: activity,
          tabs: cobalto && value.length > 1
              ? _TaxpayerTabs(
                  taxpayers: value,
                  selected: taxpayer.id,
                  onSelected: (id) => unawaited(_show(id)),
                )
              : null,
        ),
        null => _Padded(LoadStatus(message: l10n.settingsNotFound)),
      },
      AsyncError() => _Padded(
        LoadFailed(
          message: l10n.settingsLoadFailed,
          onRetry: () => ref.invalidate(taxpayersProvider),
        ),
      ),
      _ => _Padded(LoadStatus(message: l10n.settingsLoading, busy: true)),
    };
    if (!cobalto) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.settingsTitle)),
        body: body,
      );
    }
    return FormLeaveGuard(
      onLeave: _requestLeave,
      child: UnsavedChangesScope(
        changes: _changes,
        child: Scaffold(
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                CobaltoPageHeader(
                  title: l10n.cobaltoSettingsTaxpayers,
                  action: CobaltoHeaderAction.back,
                  onAction: () => unawaited(_requestLeave()),
                ),
                Expanded(child: body),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Taxpayer? _find(List<Taxpayer> taxpayers, String id) =>
      taxpayers.where((t) => t.id == id).firstOrNull;
}

/// One tab per taxpayer (Contribuyentes "Elige contribuyente").
class _TaxpayerTabs extends StatelessWidget {
  const new({
    required this.taxpayers,
    required this.selected,
    required this.onSelected,
  });

  final List<Taxpayer> taxpayers;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => CobaltoSegmentedFilter<String>(
    label: AppLocalizations.of(context).cobaltoTaxpayerTabs,
    segments: [
      for (final taxpayer in taxpayers)
        CobaltoSegment(value: taxpayer.id, label: taxpayer.displayName),
    ],
    selected: selected,
    onChanged: onSelected,
  );
}

class _Padded extends StatelessWidget {
  const new(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.all(AppSpacing.gutter), child: child);
}

class _Sections extends StatelessWidget {
  const new({
    required this.taxpayer,
    required this.cobalto,
    this.activity = false,
    this.tabs,
    super.key,
  });

  final Taxpayer taxpayer;
  final bool cobalto;

  /// Whether the "Actividad" card shows (`module_activity`, Cobalto only).
  final bool activity;
  final Widget? tabs;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final archived = taxpayer.archivedAt != null;
    final banner = FormNotice(
      tone: FormNoticeTone.info,
      message: l10n.settingsArchivedBanner,
    );
    // A few short sections (at most ~10 regimes): built eagerly, so every
    // section is in the semantics tree.
    if (cobalto) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.gutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.md,
          children: [
            ?tabs,
            if (archived) banner,
            CobaltoFormCard(
              title: l10n.settingsDataTitle,
              children: [DataSection(taxpayer: taxpayer)],
            ),
            if (activity)
              CobaltoFormCard(
                key: const ValueKey('activity-card'),
                title: l10n.activitySettingsTitle,
                children: [ActivitySection(taxpayer: taxpayer)],
              ),
            CobaltoFormCard(
              title: l10n.settingsRegimesTitle,
              children: [RegimesSection(taxpayer: taxpayer)],
            ),
            CobaltoFormCard(
              title: l10n.settingsManageTitle,
              children: [ManageSection(taxpayer: taxpayer)],
            ),
          ],
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (archived) ...[banner, const SizedBox(height: AppSpacing.lg)],
          _Heading(l10n.settingsDataTitle),
          DataSection(taxpayer: taxpayer),
          const SizedBox(height: AppSpacing.xl),
          _Heading(l10n.settingsRegimesTitle),
          RegimesSection(taxpayer: taxpayer),
          const SizedBox(height: AppSpacing.xl),
          _Heading(l10n.settingsManageTitle),
          ManageSection(taxpayer: taxpayer),
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleLarge),
    ),
  );
}
