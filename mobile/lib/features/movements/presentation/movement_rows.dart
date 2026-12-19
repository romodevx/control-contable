import 'dart:async';

import 'package:control_contable/api/generated/models/expense.dart';
import 'package:control_contable/api/generated/models/income.dart';
import 'package:control_contable/core/records/record_list.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/widgets/cobalto/movement_row.dart';
import 'package:control_contable/features/expenses/expenses_routes.dart';
import 'package:control_contable/features/expenses/presentation/expense_delete_action.dart';
import 'package:control_contable/features/incomes/incomes_routes.dart';
import 'package:control_contable/features/incomes/presentation/income_delete_action.dart';
import 'package:control_contable/features/incomes/presentation/income_labels.dart';
import 'package:control_contable/features/movements/presentation/movement_entry.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Separator between the facts of a row's second line.
const String _factSeparator = ' · ';

/// One movement (RD-4.3): tapping it opens, over the shell, an expense's
/// detail (RD-5.3) or an income's existing edit screen (no income detail
/// is designed); a swipe to the start (or the screen reader's
/// named action) deletes it at once with Undo, through the same delete as
/// the income and expense screens (allowed while read-only, as there).
///
/// The amount is the record's `amount_cents` as the server sends it.
class MovementRow extends ConsumerWidget {
  /// The row of [entry], in the list of [query].
  const new({
    required this.entry,
    required this.query,
    required this.categoryNames,
    super.key,
  });

  /// The record.
  final MovementEntry entry;

  /// The list it belongs to (what the delete hides it from).
  final RecordListQuery query;

  /// Expense category names by code (empty while unknown: the code shows).
  final Map<String, String> categoryNames;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final row = switch (entry) {
      IncomeEntry(:final income) => _income(context, l10n, ref, income),
      ExpenseEntry(:final expense) => _expense(context, l10n, ref, expense),
    };
    return _swipeToDelete(context, row);
  }

  CobaltoMovementRow _income(
    BuildContext context,
    AppLocalizations l10n,
    WidgetRef ref,
    Income income,
  ) {
    final who = counterpartyLabel(income, l10n);
    final title = income.description ?? who;
    return CobaltoMovementRow(
      kind: MovementKind.income,
      title: title,
      subtitle: _facts([
        if (income.description != null) who,
        if (income.pendingCollection) l10n.incomesPendingCollection,
      ]),
      amountCents: income.totalCents,
      hasReceipt: income.cfdiUuid != null,
      onOpen: () => unawaited(
        context.push<void>(IncomesRoutes.editOf(income.id), extra: income),
      ),
      deleteLabel: l10n.incomesDeleteTooltip(title),
      onDelete: () => unawaited(deleteIncome(context, ref, query, income)),
    );
  }

  CobaltoMovementRow _expense(
    BuildContext context,
    AppLocalizations l10n,
    WidgetRef ref,
    Expense expense,
  ) {
    final category =
        categoryNames[expense.categoryCode] ?? expense.categoryCode;
    final title = expense.description ?? category;
    return CobaltoMovementRow(
      kind: MovementKind.expense,
      title: title,
      subtitle: _facts([
        if (expense.description != null) category,
        if (!expense.deductible) l10n.expensesNotDeductible,
      ]),
      amountCents: expense.totalCents,
      hasReceipt: expense.hasCfdi,
      onOpen: () => unawaited(
        context.push<void>(ExpensesRoutes.detailOf(expense.id), extra: expense),
      ),
      deleteLabel: l10n.expensesDeleteTooltip(title),
      onDelete: () => unawaited(deleteExpense(context, ref, query, expense)),
    );
  }

  /// [facts] on one line, or none.
  String? _facts(List<String> facts) =>
      facts.isEmpty ? null : facts.join(_factSeparator);

  /// [row], deleted by a swipe to the start. The delete hides the row from
  /// its list at once, so the swipe never keeps a dismissed row around.
  Widget _swipeToDelete(BuildContext context, CobaltoMovementRow row) {
    final onDelete = row.onDelete!;
    final colors = Theme.of(context).colorScheme;
    final key = entry.key;
    return Dismissible(
      key: ValueKey('${key.type.name}-${key.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        onDelete();
        return false;
      },
      background: ColoredBox(
        color: colors.errorContainer,
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: Icon(Icons.delete_outline, color: colors.onErrorContainer),
          ),
        ),
      ),
      child: row,
    );
  }
}
