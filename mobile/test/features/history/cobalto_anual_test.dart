import 'package:control_contable/api/generated/models/history_year.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/annual/annual_routes.dart';
import 'package:control_contable/features/history/presentation/history_states.dart';
import 'package:control_contable/features/home/home_routes.dart';
import 'package:control_contable/features/tax_engine/tax_engine_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tax_engine/estimate_fixtures.dart';
import 'history_fixtures.dart';
import 'pump_history.dart';

const String _recordsMarker =
    'Cambió desde que lo viste: agregaste o cambiaste registros o datos '
    'fiscales.';

const String _engineMarker =
    'Cambió desde que lo viste: se corrigió el cálculo.';

/// A tall phone, so the whole tab is built without scrolling.
void _tall(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(400, 3000)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

final Finder _chart = find.byKey(const ValueKey('anual-chart'));
final Finder _yearTotal = find.byKey(const ValueKey('anual-year-total'));
final Finder _declaration = find.byKey(const ValueKey('anual-declaration'));

Finder _bar(String period) => find.byKey(ValueKey('anual-bar-$period'));

Finder _row(String period) => find.byKey(ValueKey('history-month-$period'));

/// The changed marks drawn over the bars.
Finder get _barMarks =>
    find.descendant(of: _chart, matching: find.byIcon(Icons.update_rounded));

/// The blocks of the tab, in reading order (each wrapped in its own
/// semantics container), from the column that holds [anchor].
List<Widget> _blocksAround(WidgetTester tester, Finder anchor) => [
  for (final block
      in tester
          .widget<Column>(
            find.ancestor(of: anchor, matching: find.byType(Column)).first,
          )
          .children)
    (block as Semantics).child!,
];

Future<void> _guidelines(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(textContrastGuideline));
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
}

/// A year whose server figures do not add up: the client must show them
/// as sent, never its own sums.
HistoryYear _unreconciled() {
  final json = historyYearJson(
    months: [
      historyMonthJson(
        '2026-02',
        tax: {
          ...historyTaxJson(isr: 40000, iva: 310000),
          'total_payable_rounded_cents': 123456,
        },
        dueDate: '2026-03-17',
      ),
    ],
  );
  json['year_totals'] = {
    'isr_payable_rounded_cents': 40000,
    'iva_payable_rounded_cents': 310000,
    'withholdings_to_remit_cents': 0,
    'total_payable_rounded_cents': 999999,
  };
  return historyFrom(json);
}

void main() {
  late HistoryHarness harness;

  setUp(() => harness = HistoryHarness());

  Future<void> openTab(WidgetTester tester, {Object? reply}) async {
    await harness.pump(
      tester,
      redesign: true,
      location: null,
      reply: reply,
      modules: {...historyModules, AppModule.annual},
    );
    await harness.go(tester, CobaltoTabRoutes.annual);
  }

  group('Anual tab (RD-8.1), flag ON', () {
    testWidgets('the tab header, the bars, the year total and the annual '
        'return card; nothing "Pagado"', (tester) async {
      _tall(tester);
      await openTab(tester);

      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Anual 2026'), findsOneWidget);
      expect(find.text('ISR + IVA de cada mes'), findsOneWidget);
      expect(find.byTooltip('Regresar'), findsNothing);
      expect(_chart, findsOneWidget);
      for (final period in ['2026-01', '2026-02', '2026-03']) {
        expect(_bar(period), findsOneWidget);
      }
      expect(find.text('Estimado'), findsOneWidget);
      expect(find.textContaining('Pagado'), findsNothing);
      expect(find.textContaining('Ya pagaste'), findsNothing);
      expect(
        find.descendant(of: _yearTotal, matching: find.text(r'$6,864.29')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _declaration,
          matching: find.text('Se presenta en abril'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the highlighted month is the current one, with its due '
        'date', (tester) async {
      _tall(tester);
      await openTab(tester);

      final inChart = find.descendant(of: _chart, matching: find.byType(Text));
      final texts = tester.widgetList<Text>(inChart).map((t) => t.data);
      expect(texts, contains('Marzo'));
      expect(texts, contains(r'$2,284.29'));
      expect(texts, contains('Estimado · vence el 17 de abril de 2026'));
    });

    testWidgets("server figures are shown verbatim, even when they don't add "
        'up', (tester) async {
      _tall(tester);
      await openTab(tester, reply: _unreconciled());

      expect(
        find.descendant(of: _yearTotal, matching: find.text(r'$9,999.99')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _chart, matching: find.text(r'$1,234.56')),
        findsOneWidget,
      );
      expect(find.text(r'$3,500.00'), findsNothing);
    });

    testWidgets('the legend sits right under the year figures, from the '
        'server', (tester) async {
      _tall(tester);
      await openTab(tester);

      final legend = find.byType(EstimateLegend);
      expect(legend, findsOneWidget);
      expect(find.text(legendText), findsOneWidget);
      final gap =
          tester.getTopLeft(legend).dy - tester.getBottomLeft(_yearTotal).dy;
      expect(gap, inInclusiveRange(0, 24));
      expect(
        tester.getTopLeft(_yearTotal).dy,
        greaterThan(tester.getBottomLeft(_chart).dy),
      );
    });

    testWidgets('a bar opens its month, and the year is read again on '
        'return', (tester) async {
      _tall(tester);
      await openTab(tester);
      final reads = harness.repository.calls.length;

      await tester.tap(_bar('2026-02'));
      await tester.pumpAndSettle();
      expect(harness.location, TaxEngineRoutes.estimateOf('2026-02'));

      await harness.back(tester);
      expect(harness.repository.calls.length, greaterThan(reads));
    });

    testWidgets('"Por mes" keeps each month row, its changed marker and its '
        'record links', (tester) async {
      _tall(tester);
      await openTab(tester);

      expect(find.text('Por mes'), findsOneWidget);
      expect(
        find.descendant(
          of: _row('2026-02'),
          matching: find.text(_recordsMarker),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _row('2026-01'), matching: find.text('Ver gastos')),
        findsOneWidget,
      );

      await tester.tap(
        find.descendant(of: _row('2026-01'), matching: find.text('Enero')),
      );
      await tester.pumpAndSettle();
      expect(harness.location, TaxEngineRoutes.estimateOf('2026-01'));
    });

    testWidgets('an engine correction marks its row and its bar', (
      tester,
    ) async {
      _tall(tester);
      await openTab(
        tester,
        reply: historyFrom(
          historyYearJson(
            months: [
              historyMonthJson(
                '2026-03',
                isCurrent: true,
                viewedAt: '2026-03-10T17:00:00Z',
                changeReason: 'engine',
              ),
              historyMonthJson(
                '2026-02',
                viewedAt: '2026-03-03T17:00:00Z',
                changeReason: 'engine',
                dueDate: '2026-03-17',
              ),
            ],
          ),
        ),
      );

      expect(
        find.descendant(
          of: _row('2026-02'),
          matching: find.text(_engineMarker),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _row('2026-02'),
          matching: find.text(_recordsMarker),
        ),
        findsNothing,
      );
      // The current month is live: never marked, in the row or the chart.
      expect(
        find.descendant(
          of: _row('2026-03'),
          matching: find.textContaining('Cambió'),
        ),
        findsNothing,
      );
      expect(_barMarks, findsOneWidget);
    });

    testWidgets('a changed month carries the mark over its bar', (
      tester,
    ) async {
      _tall(tester);
      await openTab(tester);

      // February changed (records); January is unchanged, March current.
      expect(_barMarks, findsOneWidget);
      final mark = tester.getCenter(_barMarks);
      final february = tester.getRect(_bar('2026-02'));
      expect(mark.dx, closeTo(february.center.dx, 1));
      expect(mark.dy, lessThan(february.top));
    });

    testWidgets("back from a bar's month announces its state politely", (
      tester,
    ) async {
      _tall(tester);
      await openTab(tester);

      await tester.tap(_bar('2026-01'));
      await tester.pumpAndSettle();
      // The re-read is a new year (the server's answer after the visit).
      harness.repository.replies.add(historyFrom(historyYearJson()));
      tester.takeAnnouncements();

      await harness.back(tester);

      final announced = tester.takeAnnouncements();
      expect(announced.map((a) => a.message), [
        'Enero de 2026. Visto el 14 feb.',
      ]);
      expect(announced.single.assertiveness, Assertiveness.polite);
    });

    testWidgets('every "Por mes" row is a target of at least 48 dp, the '
        'full width of the list', (tester) async {
      _tall(tester);
      await openTab(tester);

      for (final period in ['2026-01', '2026-02', '2026-03']) {
        // The row's own InkWell comes first; its record links follow.
        final target = find
            .descendant(of: _row(period), matching: find.byType(InkWell))
            .first;
        final size = tester.getSize(target);
        expect(size.height, greaterThanOrEqualTo(kMinInteractiveDimension));
        expect(size.width, tester.getSize(_row(period)).width);
        expect(size.width, greaterThanOrEqualTo(kMinInteractiveDimension));
      }
    });

    testWidgets('the bars are one labeled image, not targets: "Por mes" is '
        'the 48 dp path (plan RD-8 tap-target waiver)', (tester) async {
      final semantics = tester.ensureSemantics();
      _tall(tester);
      await openTab(tester);

      // Twelve slots cannot reach 48 dp wide at 400 dp; the bars are a
      // convenience duplicate of the rows, excluded from semantics, so a
      // screen reader or switch user meets only the 48 dp rows.
      expect(tester.getSize(_bar('2026-02')).width, lessThan(48));
      expect(
        find.bySemanticsLabel(RegExp(r'^Gráfica del ISR \+ IVA')),
        findsOneWidget,
      );
      final chart = tester.getSemantics(
        find.bySemanticsLabel(RegExp('^Gráfica del ISR')),
      );
      expect(chart.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
      expect(find.bySemanticsLabel(RegExp('^Febrero de 2026')), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('the annual return opens the estimate any time', (
      tester,
    ) async {
      _tall(tester);
      await openTab(tester);

      await tester.tap(_declaration);
      await tester.pumpAndSettle();

      expect(harness.location, AnnualRoutes.estimate);
    });

    testWidgets('module_annual OFF: no annual return card', (tester) async {
      _tall(tester);
      await harness.pump(tester, redesign: true, location: null);
      await harness.go(tester, CobaltoTabRoutes.annual);

      expect(_chart, findsOneWidget);
      expect(_declaration, findsNothing);
    });

    testWidgets('an empty year shows the empty state and the legend', (
      tester,
    ) async {
      _tall(tester);
      await openTab(
        tester,
        reply: historyFrom(
          historyYearJson(
            months: [
              historyMonthJson(
                '2026-03',
                isCurrent: true,
                hasRecords: false,
                tax: null,
                status: 'none',
              ),
            ],
          ),
        ),
      );

      expect(find.byType(HistoryEmpty), findsOneWidget);
      expect(find.byType(EstimateLegend), findsOneWidget);
      expect(_chart, findsNothing);
    });

    testWidgets('opened as a page, it has a back control', (tester) async {
      _tall(tester);
      await harness.pump(tester, redesign: true);

      expect(find.text('Anual 2026'), findsOneWidget);
      expect(find.bySemanticsLabel('Regresar'), findsOneWidget);
    });

    testWidgets('a11y: heading and guidelines', (tester) async {
      final semantics = tester.ensureSemantics();
      await openTab(tester);

      expect(
        tester.getSemantics(find.text('Anual 2026')),
        matchesSemantics(label: 'Anual 2026', isHeader: true),
      );
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });

    for (final scale in [1.3, 2.0]) {
      testWidgets('a11y at text ×$scale: guidelines, and the legend right '
          'after the year figures', (tester) async {
        final semantics = tester.ensureSemantics();
        _tall(tester);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        // Opened as a page: the same view without the shell, whose bottom
        // navigation (RD-2, 44 dp slots) is not this story's and is
        // checked on its own (see the tab variant below).
        await harness.pump(
          tester,
          redesign: true,
          modules: {...historyModules, AppModule.annual},
        );
        expect(_declaration, findsOneWidget);

        final blocks = _blocksAround(tester, _yearTotal);
        final total = blocks.indexWhere(
          (b) => b.key == const ValueKey('anual-year-total'),
        );
        expect(total, isNonNegative);
        expect(blocks[total + 1], isA<EstimateLegend>());
        final gap =
            tester.getTopLeft(find.byType(EstimateLegend)).dy -
            tester.getBottomLeft(_yearTotal).dy;
        expect(gap, inInclusiveRange(0, 24));
        await _guidelines(tester);
        semantics.dispose();
      });

      testWidgets('a11y at text ×$scale, as the tab: contrast, labels and '
          'the iOS target', (tester) async {
        final semantics = tester.ensureSemantics();
        _tall(tester);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await openTab(tester);

        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        semantics.dispose();
      });
    }
  });

  testWidgets('flag OFF: the old History, unchanged', (tester) async {
    _tall(tester);
    await harness.pump(tester);

    expect(find.widgetWithText(AppBar, 'Historial'), findsOneWidget);
    expect(find.text('Anual 2026'), findsNothing);
    expect(_chart, findsNothing);
    expect(find.text('Suma de estimados mensuales'), findsOneWidget);
  });
}
