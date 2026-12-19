import 'package:control_contable/core/widgets/cobalto/day_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';
import 'rows_nav_support.dart';

void main() {
  setUpAll(loadGoldenFonts);

  final today = DateTime(2026, 12, 9, 18, 30);

  Future<String> labelFor(WidgetTester tester, DateTime day) async {
    await pumpCobalto(tester, CobaltoDayHeader(day: day, today: today));
    return tester
        .widget<Text>(
          find.descendant(
            of: find.byType(CobaltoDayHeader),
            matching: find.byType(Text),
          ),
        )
        .data!;
  }

  testWidgets('today reads "Hoy", whatever the time of day', (tester) async {
    expect(await labelFor(tester, DateTime(2026, 12, 9)), 'Hoy');
  });

  testWidgets('the day before reads "Ayer", across a month boundary', (
    tester,
  ) async {
    expect(await labelFor(tester, DateTime(2026, 12, 8, 23, 59)), 'Ayer');
    final firstOfMonth = DateTime(2026, 12);
    await pumpCobalto(
      tester,
      CobaltoDayHeader(day: DateTime(2026, 11, 30), today: firstOfMonth),
    );
    expect(find.text('Ayer'), findsOneWidget);
  });

  testWidgets('an older day this year reads as an es-MX day and month', (
    tester,
  ) async {
    final label = await labelFor(tester, DateTime(2026, 12, 5));

    expect(label, startsWith('5 '));
    expect(label, contains('dic'));
    expect(label, isNot(contains('2026')));
  });

  testWidgets('a day in another year also reads its year', (tester) async {
    final label = await labelFor(tester, DateTime(2025, 12, 5));

    expect(label, contains('2025'));
  });

  testWidgets('the label is a heading', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpCobalto(tester, CobaltoDayHeader(day: today, today: today));

    expect(
      tester.getSemantics(find.text('Hoy')),
      matchesSemantics(label: 'Hoy', isHeader: true),
    );
    semantics.dispose();
  });

  testWidgets('nothing clips at text scale 2.0', (tester) async {
    await pumpCobalto(
      tester,
      CobaltoDayHeader(day: DateTime(2025, 9, 30), today: today),
      golden: cobaltoCase(textScale: 2),
    );

    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  });

  cobaltoGoldens(
    'day_header',
    () => CobaltoGallery(
      children: [
        CobaltoDayHeader(day: today, today: today),
        CobaltoDayHeader(day: DateTime(2026, 12, 8), today: today),
        CobaltoDayHeader(day: DateTime(2026, 12, 5), today: today),
        CobaltoDayHeader(day: DateTime(2025, 9, 30), today: today),
      ],
    ),
  );
}
