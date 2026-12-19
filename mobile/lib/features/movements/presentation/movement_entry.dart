import 'package:control_contable/api/generated/models/expense.dart';
import 'package:control_contable/api/generated/models/income.dart';
import 'package:control_contable/api/generated/models/taxpayer_regime.dart';
import 'package:control_contable/core/records/record_month.dart';
import 'package:control_contable/features/incomes/presentation/income_labels.dart';
import 'package:control_contable/features/movements/domain/movement_merge.dart';

/// One record of the Movimientos list, with the key the merged order reads.
sealed class MovementEntry {
  const new();

  /// Its booking day, type and id.
  MovementKey get key;
}

/// An income, on its booking day (the collection or invoice date, as its
/// regime books it).
final class IncomeEntry extends MovementEntry {
  /// [income] booked under one of [held].
  new(this.income, Iterable<TaxpayerRegime> held)
    : key = (
        date: bookingDateOf(income, held),
        type: MovementType.income,
        id: income.id,
      );

  /// The record as the server sent it.
  final Income income;

  @override
  final MovementKey key;
}

/// An expense, on its payment day.
final class ExpenseEntry extends MovementEntry {
  /// [expense] on its `paid_on`.
  new(this.expense)
    : key = (
        date: parseBusinessDate(expense.paidOn),
        type: MovementType.expense,
        id: expense.id,
      );

  /// The record as the server sent it.
  final Expense expense;

  @override
  final MovementKey key;
}
