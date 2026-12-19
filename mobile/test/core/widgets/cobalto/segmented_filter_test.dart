import 'package:control_contable/core/widgets/cobalto/segmented_filter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';
import 'rows_nav_support.dart';

enum _Filter { all, incomes, expenses }

const List<CobaltoSegment<_Filter>> _segments = [
  CobaltoSegment(value: _Filter.all, label: 'Todos'),
  CobaltoSegment(value: _Filter.incomes, label: 'Ingresos'),
  CobaltoSegment(value: _Filter.expenses, label: 'Gastos'),
];

void main() {
  setUpAll(loadGoldenFonts);

  Widget filter({
    _Filter selected = _Filter.all,
    ValueChanged<_Filter>? onChanged,
  }) => CobaltoSegmentedFilter<_Filter>(
    label: 'Filtrar movimientos',
    segments: _segments,
    selected: selected,
    onChanged: onChanged ?? (_) {},
  );

  testWidgets('every segment is a labeled button that says if it is selected', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpCobalto(tester, filter(selected: _Filter.incomes));

    expect(
      tester.getSemantics(find.text('Todos')),
      matchesSemantics(
        label: 'Todos',
        isButton: true,
        hasTapAction: true,
        hasSelectedState: true,
        isInMutuallyExclusiveGroup: true,
      ),
    );
    expect(
      tester.getSemantics(find.text('Ingresos')),
      matchesSemantics(
        label: 'Ingresos',
        isButton: true,
        hasTapAction: true,
        hasSelectedState: true,
        isSelected: true,
        isInMutuallyExclusiveGroup: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('the selection is not told by color alone: weight and outline', (
    tester,
  ) async {
    await pumpCobalto(tester, filter(selected: _Filter.incomes));

    final selected = tester.widget<Text>(find.text('Ingresos')).style!;
    final unselected = tester.widget<Text>(find.text('Gastos')).style!;
    expect(selected.fontWeight, isNot(unselected.fontWeight));
    expect(find.byKey(const ValueKey('segment-outline-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('segment-outline-2')), findsNothing);
  });

  testWidgets('tapping a segment reports its value', (tester) async {
    final picked = <_Filter>[];
    await pumpCobalto(tester, filter(onChanged: picked.add));

    await tester.tap(find.text('Gastos'));
    expect(picked, [_Filter.expenses]);
  });

  testWidgets('every segment is at least 48×48 (Android targets)', (
    tester,
  ) async {
    await pumpCobalto(tester, filter());

    for (final label in ['Todos', 'Ingresos', 'Gastos']) {
      expectMinTarget(
        tester,
        find.ancestor(of: find.text(label), matching: find.byType(InkWell)),
      );
    }
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  });

  testWidgets('segments sit side by side while their words fit', (
    tester,
  ) async {
    await pumpCobalto(tester, filter());

    expect(
      tester.getCenter(find.text('Todos')).dy,
      tester.getCenter(find.text('Gastos')).dy,
    );
  });

  testWidgets('at text ×2 the segments stack rather than break a word', (
    tester,
  ) async {
    await pumpCobalto(tester, filter(), golden: cobaltoCase(textScale: 2));

    final todos = tester.getRect(find.text('Todos'));
    final ingresos = tester.getRect(find.text('Ingresos'));
    expect(ingresos.top, greaterThanOrEqualTo(todos.bottom));
    // One line each: as tall as a single-line label.
    expect(ingresos.height, todos.height);
  });

  for (final brightness in Brightness.values) {
    testWidgets('nothing clips at text scale 2.0 (${brightness.name})', (
      tester,
    ) async {
      await pumpCobalto(
        tester,
        filter(),
        golden: cobaltoCase(brightness: brightness, textScale: 2),
      );

      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }

  cobaltoGoldens(
    'segmented_filter',
    () => CobaltoGallery(
      children: [
        filter(),
        filter(selected: _Filter.incomes),
        filter(selected: _Filter.expenses),
      ],
    ),
  );
}
