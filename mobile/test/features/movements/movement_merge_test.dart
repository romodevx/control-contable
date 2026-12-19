import 'package:control_contable/features/movements/domain/movement_merge.dart';
import 'package:flutter_test/flutter_test.dart';

/// A synthetic movement: its key is all the merge reads.
typedef _Item = MovementKey;

_Item _in(int day, String id) =>
    (date: DateTime(2026, 10, day), type: MovementType.income, id: id);

_Item _out(int day, String id) =>
    (date: DateTime(2026, 10, day), type: MovementType.expense, id: id);

MergedMovements<_Item> _merge(
  List<_Item> incomes,
  List<_Item> expenses, {
  bool incomesHaveMore = false,
  bool expensesHaveMore = false,
}) => mergeNewestFirst<_Item>(
  incomes: (items: incomes, hasMore: incomesHaveMore),
  expenses: (items: expenses, hasMore: expensesHaveMore),
  keyOf: (item) => item,
);

List<String> _ids(MergedMovements<_Item> merged) => [
  for (final item in merged.items) item.id,
];

void main() {
  group('compareNewestFirst', () {
    test('orders by date, newest first', () {
      expect(compareNewestFirst(_in(9, 'a'), _out(8, 'b')), lessThan(0));
      expect(compareNewestFirst(_out(8, 'b'), _in(9, 'a')), greaterThan(0));
    });

    test('on the same day an income comes before an expense', () {
      expect(compareNewestFirst(_in(8, 'z'), _out(8, 'a')), lessThan(0));
      expect(compareNewestFirst(_out(8, 'a'), _in(8, 'z')), greaterThan(0));
    });

    test('then by id, so the order is total and stable', () {
      expect(compareNewestFirst(_in(8, 'b'), _in(8, 'a')), lessThan(0));
      expect(compareNewestFirst(_in(8, 'a'), _in(8, 'a')), 0);
    });
  });

  group('mergeNewestFirst', () {
    test('interleaves two fully loaded streams by date', () {
      final merged = _merge(
        [_in(13, 'i1'), _in(8, 'i2'), _in(5, 'i3')],
        [_out(13, 'e1'), _out(8, 'e2'), _out(8, 'e3')],
      );

      expect(_ids(merged), ['i1', 'e1', 'i2', 'e2', 'e3', 'i3']);
      expect(merged.needsIncomes, isFalse);
      expect(merged.needsExpenses, isFalse);
    });

    test('keeps each stream in the order the server sent it', () {
      // Same day and type: the server's order wins, the merge never
      // compares two items of one stream.
      final merged = _merge([_in(8, 'a'), _in(8, 'c'), _in(8, 'b')], []);

      expect(_ids(merged), ['a', 'c', 'b']);
    });

    test('both streams empty: nothing to show, nothing to fetch', () {
      final merged = _merge([], []);

      expect(merged.items, isEmpty);
      expect(merged.needsIncomes, isFalse);
      expect(merged.needsExpenses, isFalse);
    });

    test('one stream exhausted: the other one shows in full', () {
      final merged = _merge([], [_out(9, 'e1'), _out(2, 'e2')]);

      expect(_ids(merged), ['e1', 'e2']);
    });

    test('stops at the tail of a stream that has more pages', () {
      // The next income page may hold one newer than e2: e2 must wait.
      final merged = _merge(
        [_in(12, 'i1'), _in(10, 'i2')],
        [_out(11, 'e1'), _out(4, 'e2')],
        incomesHaveMore: true,
      );

      expect(_ids(merged), ['i1', 'e1', 'i2']);
      expect(merged.needsIncomes, isTrue);
      expect(merged.needsExpenses, isFalse);
    });

    test('asks for the next page of the stream whose tail is needed', () {
      final merged = _merge(
        [_in(12, 'i1'), _in(1, 'i2')],
        [_out(11, 'e1')],
        incomesHaveMore: true,
        expensesHaveMore: true,
      );

      expect(_ids(merged), ['i1', 'e1']);
      expect(merged.needsIncomes, isFalse);
      expect(merged.needsExpenses, isTrue);
    });

    test('a stream with more pages and none loaded holds the other back', () {
      final merged = _merge([], [_out(9, 'e1')], incomesHaveMore: true);

      expect(merged.items, isEmpty);
      expect(merged.needsIncomes, isTrue);
    });

    test('both tails reached with more pages: both are needed', () {
      final merged = _merge(
        [_in(9, 'i1')],
        [_out(9, 'e1')],
        incomesHaveMore: true,
        expensesHaveMore: true,
      );

      expect(_ids(merged), ['i1']);
      expect(merged.needsIncomes, isTrue);
      expect(merged.needsExpenses, isFalse);
    });

    test('the last stream with more pages is needed at the end', () {
      final merged = _merge([_in(9, 'i1')], [], incomesHaveMore: true);

      expect(_ids(merged), ['i1']);
      expect(merged.needsIncomes, isTrue);
    });

    test('loading the next page extends the list without reordering it', () {
      final first = _merge(
        [_in(12, 'i1'), _in(10, 'i2')],
        [_out(11, 'e1'), _out(4, 'e2')],
        incomesHaveMore: true,
      );
      final second = _merge(
        [_in(12, 'i1'), _in(10, 'i2'), _in(6, 'i3')],
        [_out(11, 'e1'), _out(4, 'e2')],
      );

      expect(_ids(second).take(first.items.length), _ids(first));
      expect(_ids(second), ['i1', 'e1', 'i2', 'i3', 'e2']);
    });

    test('a same-day tie across an income page edge: date, then income '
        'before expense, then id; no skip, no duplicate', () {
      final incomesPage1 = [_in(13, 'i3'), _in(8, 'i2')];
      final incomesPage2 = [_in(8, 'i1'), _in(5, 'i0')];
      final expenses = [_out(8, 'e2'), _out(8, 'e1'), _out(5, 'e0')];

      final first = _merge(incomesPage1, expenses, incomesHaveMore: true);
      // The expenses of 8 oct wait: page 2 may hold an income of 8 oct.
      expect(_ids(first), ['i3', 'i2']);
      expect(first.needsIncomes, isTrue);
      expect(first.needsExpenses, isFalse);

      final all = _merge([...incomesPage1, ...incomesPage2], expenses);
      expect(_ids(all), ['i3', 'i2', 'i1', 'e2', 'e1', 'i0', 'e0']);
      expect(_ids(all).take(2), _ids(first));
      expect(
        all.items,
        [...incomesPage1, ...incomesPage2, ...expenses]
          ..sort(compareNewestFirst),
      );
      expect(all.needsIncomes, isFalse);
      expect(all.needsExpenses, isFalse);
    });

    test('a same-day tie across an expense page edge keeps the income '
        'first and the expenses by id', () {
      final incomes = [_in(8, 'i1')];
      final expensesPage1 = [_out(8, 'e3')];
      final expensesPage2 = [_out(8, 'e2'), _out(8, 'e1')];

      final first = _merge(incomes, expensesPage1, expensesHaveMore: true);
      expect(_ids(first), ['i1', 'e3']);
      expect(first.needsExpenses, isTrue);

      final all = _merge(incomes, [...expensesPage1, ...expensesPage2]);
      expect(_ids(all), ['i1', 'e3', 'e2', 'e1']);
      expect(all.needsExpenses, isFalse);
    });

    test('is linear: every item is compared at most once', () {
      var comparisons = 0;
      final incomes = [for (var d = 28; d > 0; d -= 2) _in(d, 'i$d')];
      final expenses = [for (var d = 27; d > 0; d -= 2) _out(d, 'e$d')];

      final merged = mergeNewestFirst<_Item>(
        incomes: (items: incomes, hasMore: false),
        expenses: (items: expenses, hasMore: false),
        keyOf: (item) {
          comparisons++;
          return item;
        },
      );

      expect(merged.items, hasLength(incomes.length + expenses.length));
      expect(comparisons, lessThanOrEqualTo(2 * merged.items.length));
    });
  });

  group('groupByDay', () {
    test('groups consecutive movements of one calendar day', () {
      final days = groupByDay<_Item>([
        _in(13, 'a'),
        _out(13, 'b'),
        _out(8, 'c'),
        _in(5, 'd'),
      ], (item) => item.date);

      expect([for (final d in days) d.day.day], [13, 8, 5]);
      expect([for (final d in days) d.items.length], [2, 1, 1]);
    });

    test('nothing to group: no days', () {
      expect(groupByDay<_Item>([], (item) => item.date), isEmpty);
    });
  });
}
