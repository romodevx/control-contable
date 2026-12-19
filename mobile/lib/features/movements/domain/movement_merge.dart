import 'package:flutter/foundation.dart';

/// Which list a movement comes from. The order is the tie-break on one
/// day: an income comes before an expense.
enum MovementType {
  /// From the incomes list.
  income,

  /// From the expenses list.
  expense,
}

/// What the merged order reads of a movement: its booking day, its type
/// and its id.
typedef MovementKey = ({DateTime date, MovementType type, String id});

/// The pages of one list loaded so far, in the server's order (newest
/// first), and whether the server has more.
typedef MovementStream<T> = ({List<T> items, bool hasMore});

/// The movements that can be shown in order, and which list must load its
/// next page before more can.
typedef MergedMovements<T> = ({
  List<T> items,
  bool needsIncomes,
  bool needsExpenses,
});

/// Newest first; on one day an income before an expense; then by id
/// (descending), so the order is total and stable.
int compareNewestFirst(MovementKey a, MovementKey b) {
  final byDate = b.date.compareTo(a.date);
  if (byDate != 0) return byDate;
  final byType = a.type.index.compareTo(b.type.index);
  if (byType != 0) return byType;
  return b.id.compareTo(a.id);
}

/// Merges the loaded pages of [incomes] and [expenses] (each already
/// newest first, as the server pages them) into one newest-first list
/// (PLAN-redesign-cobalto RD-4.1, §6 "Movimientos Todos").
///
/// A two-way merge that stops at the loaded tail of a list that still has
/// pages: the next page could hold a movement newer than anything left in
/// the other list, so nothing past that point is placed yet. The result
/// says which list to page next; a list loads only when its tail is
/// needed, never everything up front. Each list keeps the server's order;
/// [compareNewestFirst] only decides between the two heads.
///
/// O(n) time over the n loaded movements ([keyOf] runs once per item) and
/// O(n) for the result, which holds references to the loaded pages only.
MergedMovements<T> mergeNewestFirst<T>({
  required MovementStream<T> incomes,
  required MovementStream<T> expenses,
  required MovementKey Function(T item) keyOf,
}) {
  final a = incomes.items;
  final b = expenses.items;
  final merged = <T>[];
  var i = 0;
  var j = 0;
  var headA = a.isEmpty ? null : keyOf(a.first);
  var headB = b.isEmpty ? null : keyOf(b.first);
  while (headA != null && headB != null) {
    if (compareNewestFirst(headA, headB) <= 0) {
      merged.add(a[i++]);
      headA = i < a.length ? keyOf(a[i]) : null;
    } else {
      merged.add(b[j++]);
      headB = j < b.length ? keyOf(b[j]) : null;
    }
  }
  final waitsOnIncomes = i == a.length && incomes.hasMore;
  final waitsOnExpenses = j == b.length && expenses.hasMore;
  if (waitsOnIncomes || waitsOnExpenses) {
    return (
      items: merged,
      needsIncomes: waitsOnIncomes,
      needsExpenses: waitsOnExpenses,
    );
  }
  // One list is drained for good: the rest of the other one follows, and
  // the end of the list is reached.
  merged
    ..addAll(a.skip(i))
    ..addAll(b.skip(j));
  return (
    items: merged,
    needsIncomes: incomes.hasMore,
    needsExpenses: expenses.hasMore,
  );
}

/// One day of movements.
@immutable
class MovementDay<T> {
  /// The movements [items] of [day].
  const new({required this.day, required this.items});

  /// The calendar day.
  final DateTime day;

  /// Its movements, in list order.
  final List<T> items;
}

/// [items] (newest first) cut into runs of one calendar day, as
/// [dayOf] reads it. O(n).
List<MovementDay<T>> groupByDay<T>(
  List<T> items,
  DateTime Function(T item) dayOf,
) {
  final days = <MovementDay<T>>[];
  for (final item in items) {
    final at = dayOf(item);
    final day = DateTime(at.year, at.month, at.day);
    if (days.isEmpty || days.last.day != day) {
      days.add(MovementDay(day: day, items: [item]));
    } else {
      days.last.items.add(item);
    }
  }
  return days;
}
