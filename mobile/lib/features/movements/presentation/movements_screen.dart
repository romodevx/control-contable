import 'package:control_contable/api/generated/models/taxpayer.dart';
import 'package:control_contable/core/records/month_switcher.dart';
import 'package:control_contable/core/records/record_month.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/time/clock.dart';
import 'package:control_contable/core/widgets/cobalto/segmented_filter.dart';
import 'package:control_contable/core/widgets/load_status.dart';
import 'package:control_contable/features/movements/presentation/movement_list.dart';
import 'package:control_contable/features/taxpayers/application/active_taxpayer.dart';
import 'package:control_contable/features/taxpayers/application/taxpayer_list.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The Cobalto Movimientos tab body (PLAN-redesign-cobalto RD-4): the
/// active taxpayer's incomes and expenses of one month in one list, newest
/// first, with a month switcher and the Todos / Ingresos / Gastos filter.
///
/// Tab-native: no app bar of its own and no floating button (Capturar, in
/// the bottom navigation, records). [showIncomes] and [showExpenses] say
/// which lists exist (their modules); at least one is `true`.
class MovementsScreen extends ConsumerWidget {
  /// Creates the screen; [onCapture] opens Capturar (the empty month's
  /// action).
  const new({
    required this.showIncomes,
    required this.showExpenses,
    required this.onCapture,
    super.key,
  }) : assert(showIncomes || showExpenses, 'one list at least');

  /// Whether incomes are listed.
  final bool showIncomes;

  /// Whether expenses are listed.
  final bool showExpenses;

  /// Opens Capturar.
  final VoidCallback onCapture;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final active = ref.watch(activeTaxpayerProvider);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Title(),
            Expanded(
              child: switch (active) {
                AsyncData(value: final Taxpayer taxpayer) => _MonthView(
                  key: ValueKey(taxpayer.id),
                  taxpayer: taxpayer,
                  showIncomes: showIncomes,
                  showExpenses: showExpenses,
                  onCapture: onCapture,
                ),
                AsyncData() => _Padded(
                  Text(
                    l10n.incomesNoTaxpayer,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ),
                AsyncError() => _Padded(
                  LoadFailed(
                    message: l10n.cobaltoMovementsLoadFailed,
                    onRetry: () => ref.invalidate(taxpayersProvider),
                  ),
                ),
                _ => _Padded(
                  LoadStatus(message: l10n.cobaltoMovementsLoading, busy: true),
                ),
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// The tab's title, a heading (artboard "Movimientos").
class _Title extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.gutter,
      AppSpacing.md,
      AppSpacing.gutter,
      AppSpacing.xs,
    ),
    child: Semantics(
      header: true,
      child: Text(
        AppLocalizations.of(context).cobaltoNavMovements,
        style: Theme.of(context).textTheme.headlineMedium,
      ),
    ),
  );
}

class _Padded extends StatelessWidget {
  const new(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.all(AppSpacing.gutter), child: child);
}

/// One month of [taxpayer]'s movements, with its month and filter choice
/// (kept while another tab is open).
class _MonthView extends ConsumerStatefulWidget {
  const new({
    required this.taxpayer,
    required this.showIncomes,
    required this.showExpenses,
    required this.onCapture,
    super.key,
  });

  final Taxpayer taxpayer;
  final bool showIncomes;
  final bool showExpenses;
  final VoidCallback onCapture;

  @override
  ConsumerState<_MonthView> createState() => _MonthViewState();
}

class _MonthViewState extends ConsumerState<_MonthView> {
  late RecordMonth _month = RecordMonth.current(ref.read(clockProvider)());
  MovementFilter _filter = MovementFilter.all;

  bool get _canFilter => widget.showIncomes && widget.showExpenses;

  /// The filter in effect: with one list only, that list.
  MovementFilter get _shown =>
      switch ((widget.showIncomes, widget.showExpenses)) {
        (true, false) => MovementFilter.incomes,
        (false, true) => MovementFilter.expenses,
        _ => _filter,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return MonthSwitcher(
      month: _month,
      latest: RecordMonth.current(ref.watch(clockProvider)()),
      onChanged: (month) => setState(() => _month = month),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_canFilter)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: CobaltoSegmentedFilter<MovementFilter>(
                label: l10n.cobaltoMovementsFilterLabel,
                segments: [
                  CobaltoSegment(
                    value: MovementFilter.all,
                    label: l10n.cobaltoMovementsFilterAll,
                  ),
                  CobaltoSegment(
                    value: MovementFilter.incomes,
                    label: l10n.cobaltoMovementsFilterIncomes,
                  ),
                  CobaltoSegment(
                    value: MovementFilter.expenses,
                    label: l10n.cobaltoMovementsFilterExpenses,
                  ),
                ],
                selected: _filter,
                onChanged: (filter) => setState(() => _filter = filter),
              ),
            ),
          Expanded(
            child: MovementList(
              taxpayer: widget.taxpayer,
              month: _month,
              filter: _shown,
              onCapture: widget.onCapture,
            ),
          ),
        ],
      ),
    );
  }
}
