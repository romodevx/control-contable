import 'package:control_contable/api/generated/models/expense.dart';
import 'package:control_contable/api/generated/models/income.dart';
import 'package:control_contable/api/generated/models/taxpayer.dart';
import 'package:control_contable/core/records/record_empty_state.dart';
import 'package:control_contable/core/records/record_list.dart';
import 'package:control_contable/core/records/record_month.dart';
import 'package:control_contable/core/records/record_page_footer.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/time/clock.dart';
import 'package:control_contable/core/widgets/cobalto/day_header.dart';
import 'package:control_contable/core/widgets/cobalto/section_card.dart';
import 'package:control_contable/core/widgets/cobalto/text_weight.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/core/widgets/load_status.dart';
import 'package:control_contable/features/expenses/application/expense_list.dart';
import 'package:control_contable/features/expenses/presentation/expense_category_names.dart';
import 'package:control_contable/features/incomes/application/income_list.dart';
import 'package:control_contable/features/movements/domain/movement_merge.dart';
import 'package:control_contable/features/movements/presentation/movement_entry.dart';
import 'package:control_contable/features/movements/presentation/movement_rows.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Which movements the list shows.
enum MovementFilter {
  /// Incomes and expenses, merged by date ("Todos").
  all,

  /// Incomes only.
  incomes,

  /// Expenses only.
  expenses;

  /// Whether incomes are listed.
  bool get hasIncomes => this != expenses;

  /// Whether expenses are listed.
  bool get hasExpenses => this != incomes;
}

/// One month of [taxpayer]'s movements under [filter] (RD-4.1, RD-4.2).
///
/// Reads the same providers as the income and expense screens (one source
/// of truth, the same delete and Undo) and merges their pages with
/// [mergeNewestFirst]: a list pages only when the merged order reaches its
/// loaded tail. The summary counts come from the server's month totals;
/// rows show each record's server amount. A list that fails shows its
/// error with a retry above the other list's movements, which stay in
/// order; when every list fails, one error with one retry.
class MovementList extends ConsumerWidget {
  /// The list of [taxpayer]'s [month] under [filter].
  const new({
    required this.taxpayer,
    required this.month,
    required this.filter,
    required this.onCapture,
    super.key,
  });

  /// Whose movements.
  final Taxpayer taxpayer;

  /// The month shown.
  final RecordMonth month;

  /// Which lists are shown.
  final MovementFilter filter;

  /// Opens Capturar (the empty month's action).
  final VoidCallback onCapture;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final RecordListQuery query = (
      taxpayerId: taxpayer.id,
      period: month.period,
      regime: null,
    );
    final incomes = filter.hasIncomes
        ? ref.watch(incomeListProvider(query))
        : null;
    final expenses = filter.hasExpenses
        ? ref.watch(expenseListProvider(query))
        : null;
    final shown = [?incomes, ?expenses];
    if (shown.any((list) => list.value == null && !list.hasError)) {
      return _Padded(
        LoadStatus(message: l10n.cobaltoMovementsLoading, busy: true),
      );
    }
    void retryIncomes() => ref.invalidate(incomeListProvider(query));
    void retryExpenses() => ref.invalidate(expenseListProvider(query));
    final incomesFailed = incomes != null && incomes.value == null;
    final expensesFailed = expenses != null && expenses.value == null;
    if (shown.every((list) => list.value == null)) {
      return _Padded(
        LoadFailed(
          message: switch (filter) {
            MovementFilter.all => l10n.cobaltoMovementsLoadFailed,
            MovementFilter.incomes => l10n.incomesLoadFailed,
            MovementFilter.expenses => l10n.expensesLoadFailed,
          },
          onRetry: () {
            if (incomesFailed) retryIncomes();
            if (expensesFailed) retryExpenses();
          },
        ),
      );
    }
    final view = _MonthMovements(
      incomes: incomes?.value,
      expenses: expenses?.value,
      taxpayer: taxpayer,
    );
    final isEmpty = view.isEmpty && !incomesFailed && !expensesFailed;
    final header = _Header(
      // An empty month says so in words below, not as "0 movimientos".
      summary: isEmpty ? null : _summary(l10n, view),
      legend: view.expenses?.legend,
      failures: [
        if (incomesFailed)
          (message: l10n.incomesLoadFailed, onRetry: retryIncomes),
        if (expensesFailed)
          (message: l10n.expensesLoadFailed, onRetry: retryExpenses),
      ],
    );
    if (isEmpty) {
      return ListView(
        children: [
          header,
          RecordEmptyState(
            title: _emptyTitle(context, l10n),
            body: switch (filter) {
              MovementFilter.all => l10n.cobaltoMovementsEmptyBody,
              MovementFilter.incomes => l10n.incomesEmptyBody,
              MovementFilter.expenses => l10n.expensesEmptyBody,
            },
            actionLabel: l10n.cobaltoNavCapture,
            onAction: onCapture,
          ),
        ],
      );
    }
    return _Loaded(
      view: view,
      header: header,
      query: query,
      categoryNames: filter.hasExpenses
          ? watchExpenseCategoryNames(
              ref,
              taxpayer: taxpayer,
              period: month.period,
            )
          : const {},
    );
  }

  String _emptyTitle(BuildContext context, AppLocalizations l10n) {
    final name = MaterialLocalizations.of(context)
        .formatMonthYear(month.firstDay);
    return switch (filter) {
      MovementFilter.all => l10n.cobaltoMovementsEmptyTitle(name),
      MovementFilter.incomes => l10n.incomesEmptyTitle(name),
      MovementFilter.expenses => l10n.expensesEmptyTitle(name),
    };
  }

  /// "4 movimientos · 2 ingresos", "2 gastos": counts of the whole month
  /// from the server totals (never of the loaded pages); none while a
  /// list it counts is missing.
  String? _summary(AppLocalizations l10n, _MonthMovements view) {
    final incomes = view.incomes?.totals.count;
    final expenses = view.expenses?.totals.count;
    return switch (filter) {
      MovementFilter.all when incomes != null && expenses != null =>
        l10n.cobaltoMovementsSummaryAll(
          l10n.cobaltoMovementsCount(incomes + expenses),
          l10n.incomesCount(incomes),
        ),
      MovementFilter.incomes when incomes != null => l10n.incomesCount(incomes),
      MovementFilter.expenses when expenses != null => l10n.expensesCount(
        expenses,
      ),
      _ => null,
    };
  }
}

/// The loaded lists of one month, merged.
final class _MonthMovements {
  new({
    required this.incomes,
    required this.expenses,
    required Taxpayer taxpayer,
  }) : merged = mergeNewestFirst<MovementEntry>(
         incomes: (
           items: [
             for (final income in incomes?.items ?? const <Income>[])
               IncomeEntry(income, taxpayer.regimes),
           ],
           hasMore: incomes?.hasMore ?? false,
         ),
         expenses: (
           items: [
             for (final expense in expenses?.items ?? const <Expense>[])
               ExpenseEntry(expense),
           ],
           hasMore: expenses?.hasMore ?? false,
         ),
         keyOf: (entry) => entry.key,
       );

  final IncomeListState? incomes;
  final ExpenseListState? expenses;
  final MergedMovements<MovementEntry> merged;

  /// Nothing to show and nothing left to load.
  bool get isEmpty =>
      merged.items.isEmpty && !merged.needsIncomes && !merged.needsExpenses;
}

typedef _Failure = ({String message, VoidCallback onRetry});

/// Above the days: the summary, the expenses legend and a failed list's
/// error with its retry.
class _Header extends StatelessWidget {
  const new({
    required this.summary,
    required this.legend,
    required this.failures,
  });

  final String? summary;
  final String? legend;
  final List<_Failure> failures;

  @override
  Widget build(BuildContext context) {
    final summary = this.summary;
    final legend = this.legend;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.sm,
        AppSpacing.gutter,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.xs,
        children: [
          if (summary != null)
            Text(
              summary,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.weighted(FontWeight.w600, context.tokens.typography),
            ),
          if (legend != null) EstimateLegend(text: legend),
          for (final failure in failures)
            LoadFailed(message: failure.message, onRetry: failure.onRetry),
        ],
      ),
    );
  }
}

class _Loaded extends ConsumerWidget {
  const new({
    required this.view,
    required this.header,
    required this.query,
    required this.categoryNames,
  });

  final _MonthMovements view;
  final Widget header;
  final RecordListQuery query;
  final Map<String, String> categoryNames;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final today = businessToday(ref.watch(clockProvider)());
    final days = groupByDay(view.merged.items, (entry) => entry.key.date);
    final footers = [
      if (view.merged.needsIncomes)
        if (view.incomes case final incomes?)
          RecordPageFooter(
            hasMore: incomes.hasMore,
            isLoading: incomes.isLoadingMore,
            failed: incomes.loadMoreFailed,
            onLoadMore: ref.read(incomeListProvider(query).notifier).loadMore,
            loadingMessage: l10n.incomesLoading,
            failedMessage: l10n.incomesLoadFailed,
          ),
      if (view.merged.needsExpenses)
        if (view.expenses case final expenses?)
          RecordPageFooter(
            hasMore: expenses.hasMore,
            isLoading: expenses.isLoadingMore,
            failed: expenses.loadMoreFailed,
            onLoadMore: ref.read(expenseListProvider(query).notifier).loadMore,
            loadingMessage: l10n.expensesLoading,
            failedMessage: l10n.expensesLoadFailed,
          ),
    ];
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      itemCount: days.length + footers.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) return header;
        final dayIndex = index - 1;
        if (dayIndex >= days.length) return footers[dayIndex - days.length];
        final day = days[dayIndex];
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CobaltoDayHeader(day: day.day, today: today),
              CobaltoSectionCard(
                children: [
                  for (final entry in day.items)
                    MovementRow(
                      entry: entry,
                      query: query,
                      categoryNames: categoryNames,
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Padded extends StatelessWidget {
  const new(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.all(AppSpacing.gutter), child: child);
}
