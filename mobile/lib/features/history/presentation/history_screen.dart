import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/core/router/back_navigation.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/time/clock.dart';
import 'package:control_contable/core/widgets/cobalto/page_header.dart';
import 'package:control_contable/core/widgets/cobalto/redesign_switch.dart';
import 'package:control_contable/features/history/application/history.dart';
import 'package:control_contable/features/history/domain/history_years.dart';
import 'package:control_contable/features/history/presentation/cobalto/cobalto_anual_view.dart';
import 'package:control_contable/features/history/presentation/history_states.dart';
import 'package:control_contable/features/history/presentation/history_year_picker.dart';
import 'package:control_contable/features/history/presentation/history_year_view.dart';
import 'package:control_contable/features/taxpayers/application/active_taxpayer.dart';
import 'package:control_contable/features/taxpayers/domain/periods.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// History of the active taxpayer (M8-05): a fiscal-year picker (the
/// current year by default), then every month of it, newest first, with
/// its totals, status and changed marker. Pull down to read it again.
///
/// With `module_redesign_cobalto` on it is the Anual tab
/// (PLAN-redesign-cobalto RD-8.1): the same providers, picker, load states
/// and refresh under an "Anual 2026" header, the year drawn by
/// [CobaltoAnualView]. As the tab ([isTab]) the header has no back
/// control; opened as a page it has one.
class HistoryScreen extends ConsumerWidget {
  /// Creates the screen; [isTab] when it is the Cobalto Anual tab.
  const new({this.isTab = false, super.key});

  /// Whether the screen is the Cobalto shell's Anual tab.
  final bool isTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final currentYear = periodMonth(currentPeriod(ref.watch(clockProvider)()))
        .year;
    final year = ref.watch(historyChosenYearProvider) ?? currentYear;
    final taxpayer = ref.watch(activeTaxpayerProvider);
    final taxpayerId = taxpayer.value?.id;
    final query = taxpayerId == null
        ? null
        : (taxpayerId: taxpayerId, fiscalYear: year);
    final isCobalto = watchRedesign(ref);
    final list = RefreshIndicator(
      onRefresh: () => _refresh(ref, query),
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.gutter),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          HistoryYearPicker(
            years: historyYears(currentYear),
            selected: year,
            onSelected: (chosen) => ref
                .read(historyChosenYearProvider.notifier)
                .select(chosen, current: currentYear),
          ),
          SizedBox(height: isCobalto ? AppSpacing.md : AppSpacing.xl),
          if (query != null)
            _HistoryContent(query: query, isCobalto: isCobalto)
          else if (taxpayer.isLoading)
            const HistorySkeleton()
          else
            HistoryMessage(message: l10n.historyNoTaxpayer),
        ],
      ),
    );
    if (!isCobalto) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.historyTitle)),
        body: list,
      );
    }
    final title = l10n.cobaltoAnnualTitle('$year');
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isTab)
              _TabHeader(title: title, subtitle: l10n.cobaltoAnnualSubtitle)
            else
              CobaltoPageHeader(
                title: title,
                subtitle: l10n.cobaltoAnnualSubtitle,
                action: CobaltoHeaderAction.back,
                onAction: () => popOrGo(context),
              ),
            Expanded(child: list),
          ],
        ),
      ),
    );
  }

  static Future<void> _refresh(WidgetRef ref, HistoryQuery? query) async {
    if (query == null) return;
    try {
      final reloaded = ref.refresh(historyYearProvider(query).future);
      await reloaded;
    } on ApiFailure {
      // The provider holds the failure; the screen shows it with a retry.
    }
  }
}

class _HistoryContent extends ConsumerWidget {
  const new({required this.query, required this.isCobalto});

  final HistoryQuery query;

  /// Whether the year is drawn in the Cobalto look.
  final bool isCobalto;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(historyYearProvider(query));
    // Also called on return from a month, when this row may be gone.
    void reload() {
      if (context.mounted) ref.invalidate(historyYearProvider(query));
    }

    // A failed re-read shows the failure, never the stale year (§5).
    if (history.error case final error? when !history.isLoading) {
      return HistoryFailure(error: error, onRetry: reload);
    }
    if (history.value case final loaded?) {
      return isCobalto
          ? CobaltoAnualView(year: loaded, onReturn: reload)
          : HistoryYearView(year: loaded, onReturn: reload);
    }
    return const HistorySkeleton();
  }
}

/// The Anual tab's title, a heading, over what the bars show (artboard
/// Anual: "Anual 2026", "ISR + IVA de cada mes").
class _TabHeader extends StatelessWidget {
  const new({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.md,
        AppSpacing.gutter,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.xxs,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: text.headlineMedium),
          ),
          Text(
            subtitle,
            style: text.bodyMedium?.copyWith(
              color: context.tokens.colors.muted,
            ),
          ),
        ],
      ),
    );
  }
}
