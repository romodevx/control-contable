import 'package:control_contable/api/generated/models/breakdown.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/tax_engine/presentation/breakdown_screen.dart';
import 'package:control_contable/features/tax_engine/presentation/cobalto/cobalto_breakdown_view.dart';
import 'package:control_contable/features/tax_engine/tax_engine_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'breakdown_fixtures.dart';
import 'estimate_fixtures.dart';
import 'pump_estimate.dart';

final String _breakdown612 = TaxEngineRoutes.breakdown(
  fixtureTaxpayerId,
  '2026-03',
  '612',
);

Finder _line(int seq) => find.byKey(ValueKey('line-$seq'));

Finder _inLine(int seq, Finder finder) =>
    find.descendant(of: _line(seq), matching: finder);

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: find
        .descendant(
          of: find.byType(BreakdownScreen),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
}

Future<void> _open(
  EstimateHarness harness,
  WidgetTester tester, {
  Object? reply,
  bool redesign = true,
}) async {
  if (reply != null) harness.repository.breakdownFallback = reply;
  await harness.pump(tester, location: _breakdown612, redesign: redesign);
}

/// The blocks of the Cobalto breakdown, in reading order, unwrapped from
/// their screen-reader containers.
List<Widget> _blocks(WidgetTester tester) => [
  for (final block
      in tester
          .widget<Column>(find.byKey(CobaltoBreakdownView.blocksKey))
          .children)
    (block as Semantics).child!,
];

Breakdown _incomplete() => breakdownFrom(
  breakdownJson(
    regime: regimeJson(
      '612',
      status: 'incomplete',
      isrCents: 415096,
      missingInputs: [
        {
          'key': 'prior_provisional_payments',
          'label': 'Pagos provisionales anteriores del ejercicio',
          'months': ['2026-01', '2026-02'],
        },
      ],
    ),
    disclaimers: [notTaxAdvice, incompleteInputsDisclaimer],
  ),
);

void main() {
  late EstimateHarness harness;

  setUp(() => harness = EstimateHarness());

  group('Cómo se calcula (RD-7.1 breakdown), flag ON', () {
    testWidgets('the Cobalto header names the month and regime', (
      tester,
    ) async {
      await _open(harness, tester);

      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Cómo se calcula'), findsOneWidget);
      expect(find.text('marzo de 2026 · Régimen 612'), findsOneWidget);
      expect(find.text('Desglose'), findsNothing);
    });

    testWidgets('"Tus datos" opens the regime inputs of the year', (
      tester,
    ) async {
      await _open(harness, tester);

      await tester.tap(find.text('Tus datos'));
      await tester.pumpAndSettle();

      expect(
        harness.location,
        TaxEngineRoutes.taxInputs(fixtureTaxpayerId, '612', fiscalYear: 2026),
      );
    });

    testWidgets('a subtraction reads with its operator and the server '
        'amount', (tester) async {
      final semantics = tester.ensureSemantics();
      await _open(harness, tester);

      expect(_inLine(2, find.text(r'$30,000.00')), findsOneWidget);
      expect(_inLine(2, find.text('−')), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'menos Deducciones pagadas acumuladas ene–mar: 30,000 pesos',
        ),
        findsOneWidget,
      );
      expect(_inLine(3, find.text('=')), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('a result is the server figure even when the steps do not '
        'add up to it', (tester) async {
      final lines = [...isrLines612];
      lines[2] = {...lines[2], 'amount_cents': 1234};
      await _open(
        harness,
        tester,
        reply: breakdownFrom(breakdownJson(lines: lines)),
      );

      expect(_inLine(3, find.text(r'$12.34')), findsOneWidget);
      expect(find.text(r'$60,000.00'), findsNothing);
    });

    testWidgets('each tax is a card; the legend follows the last one', (
      tester,
    ) async {
      await _open(harness, tester);

      expect(find.byKey(const ValueKey('group-isr')), findsOneWidget);
      expect(find.byKey(const ValueKey('group-iva')), findsOneWidget);
      final blocks = _blocks(tester);
      final lastGroup = blocks.lastIndexWhere(
        (b) => b.key == const ValueKey('group-iva'),
      );
      expect(blocks[lastGroup + 1], isA<EstimateLegend>());
      await _reveal(tester, find.text(legendText));
      expect(find.text(legendText), findsOneWidget);
    });

    testWidgets('incomplete: what is missing, and every figure that '
        'depends on it marked', (tester) async {
      await _open(harness, tester, reply: _incomplete());

      expect(find.text('Falta:'), findsOneWidget);
      expect(find.text('Completa tus datos'), findsOneWidget);
      await _reveal(tester, _line(3));
      expect(
        _inLine(3, find.text('Base gravable (incompleto)')),
        findsOneWidget,
      );
      expect(
        _inLine(1, find.textContaining('(incompleto)')),
        findsNothing,
        reason: 'a sum of the records does not depend on the inputs',
      );
    });

    testWidgets('a failure offers a retry that reads again', (tester) async {
      harness.repository.breakdownReplies.add(const ApiUnreachable());
      await _open(harness, tester);

      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();

      expect(harness.repository.breakdownCalls, hasLength(2));
      expect(find.byKey(CobaltoBreakdownView.blocksKey), findsOneWidget);
    });

    testWidgets('a11y: heading, back control and guidelines', (tester) async {
      final semantics = tester.ensureSemantics();
      await _open(harness, tester);

      expect(
        tester.getSemantics(find.text('Cómo se calcula')),
        matchesSemantics(label: 'Cómo se calcula', isHeader: true),
      );
      expect(find.bySemanticsLabel('Regresar'), findsOneWidget);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      semantics.dispose();
    });
  });

  testWidgets('flag OFF: the old breakdown, unchanged', (tester) async {
    await _open(harness, tester, redesign: false);

    expect(find.text('Desglose'), findsOneWidget);
    expect(find.byKey(CobaltoBreakdownView.blocksKey), findsNothing);
    expect(find.text('Cómo se calcula'), findsNothing);
  });
}
