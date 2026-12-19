import 'dart:async';

import 'package:control_contable/api/generated/models/economic_activity.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/load_status.dart';
import 'package:control_contable/features/taxpayers/application/activity_catalog_search.dart';
import 'package:control_contable/features/taxpayers/application/activity_timer.dart';
import 'package:control_contable/features/taxpayers/data/economic_activity_repository.dart';
import 'package:control_contable/features/taxpayers/domain/activity_text.dart';
import 'package:control_contable/features/taxpayers/presentation/activity_copy.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Share of the screen height the picker sheet takes.
const double _sheetHeight = 0.92;

/// Opens the SAT catalog picker; answers the activity tapped, or `null`
/// when the user closed it.
Future<EconomicActivity?> showActivityPicker(BuildContext context) =>
    showModalBottomSheet<EconomicActivity>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => const FractionallySizedBox(
        heightFactor: _sheetHeight,
        child: ActivityPicker(),
      ),
    );

/// The SAT economic-activity catalog picker (LG-2.5, ADR-0017): a search
/// field (debounced, `GET /v1/economic-activities?q=`), one tappable row
/// per activity with its SAT description and code, and "Ver más" for the
/// next cursor page. It makes no AI call; the Giro step and the Ajustes
/// "Actividad" card share it. A tap pops the activity.
class ActivityPicker extends ConsumerStatefulWidget {
  /// The picker.
  const new({super.key});

  @override
  ConsumerState<ActivityPicker> createState() => _ActivityPickerState();
}

class _ActivityPickerState extends ConsumerState<ActivityPicker> {
  late final ActivityCatalogSearch _search = ActivityCatalogSearch(
    repository: ref.read(economicActivityRepositoryProvider),
    startTimer: ref.read(activityTimerProvider),
  );

  @override
  void initState() {
    super.initState();
    unawaited(_search.start());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              AppSpacing.gutter,
              AppSpacing.sm,
              AppSpacing.xxs,
              0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      l10n.activityPickerTitle,
                      style: text.titleLarge,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: l10n.activityPickerClose,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.gutter),
            child: TextField(
              key: const ValueKey('activity-search'),
              decoration: InputDecoration(
                labelText: l10n.activityPickerSearch,
                helperText: l10n.activityPickerSearchHint,
                helperMaxLines: 2,
                prefixIcon: const Icon(Icons.search),
              ),
              textInputAction: TextInputAction.search,
              inputFormatters: [
                FilteringTextInputFormatter.deny(
                  RegExp('[\r\n\u2028\u2029]'),
                  replacementString: ' ',
                ),
                LengthLimitingTextInputFormatter(activityQueryMaxLength),
              ],
              onChanged: _search.search,
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: _search,
              builder: (context, _) => _Results(search: _search),
            ),
          ),
        ],
      ),
    );
  }
}

class _Results extends StatelessWidget {
  const new({required this.search});

  final ActivityCatalogSearch search;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final failure = search.failure;
    if (search.items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
        child: switch (search.status) {
          ActivitySearchStatus.failed => LoadFailed(
            message: describeSearchFailure(failure!, search.retryAfter, l10n),
            onRetry: () => unawaited(search.retry()),
          ),
          ActivitySearchStatus.ready => LoadStatus(
            message: l10n.activityPickerEmpty,
          ),
          _ => LoadStatus(message: l10n.activityPickerLoading, busy: true),
        },
      );
    }
    final rows = search.items;
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      itemCount: rows.length + 1,
      itemBuilder: (context, index) => index < rows.length
          ? ActivityRow(
              activity: rows[index],
              onTap: () => Navigator.of(context).pop(rows[index]),
            )
          : _Footer(search: search),
    );
  }
}

/// One catalog row: the SAT description and its code.
class ActivityRow extends StatelessWidget {
  /// The row of [activity], chosen with [onTap].
  const new({required this.activity, required this.onTap, super.key});

  /// The catalog activity.
  final EconomicActivity activity;

  /// The user chose it.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      title: Text(activity.description),
      subtitle: Text(
        l10n.activityCode(activity.code),
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: context.tokens.colors.muted),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

class _Footer extends StatelessWidget {
  const new({required this.search});

  final ActivityCatalogSearch search;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final Widget child;
    if (search.loadingMore) {
      child = LoadStatus(message: l10n.activityPickerLoading, busy: true);
    } else if (search.status == ActivitySearchStatus.failed) {
      child = LoadFailed(
        message: describeSearchFailure(
          search.failure!,
          search.retryAfter,
          l10n,
        ),
        onRetry: () => unawaited(search.retry()),
      );
    } else if (search.hasMore) {
      child = Center(
        child: OutlinedButton(
          onPressed: () => unawaited(search.loadMore()),
          child: Text(l10n.activityPickerMore),
        ),
      );
    } else {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.gutter),
      child: child,
    );
  }
}
