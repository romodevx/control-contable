import 'dart:async';

import 'package:control_contable/api/generated/models/taxpayer_estimate.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/core/router/app_router.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/tax_engine/presentation/cobalto/cobalto_estimate_view.dart';
import 'package:control_contable/features/tax_engine/presentation/estimate_screen.dart';
import 'package:control_contable/features/tax_engine/tax_engine_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'estimate_fixtures.dart';
import 'pump_estimate.dart';

/// Scrolls [finder] into view.
Future<void> _reveal(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: find
        .descendant(
          of: find.byType(EstimateScreen),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
}

Finder _inTotal(Finder finder) => find.descendant(
  of: find.byKey(CobaltoEstimateView.totalKey),
  matching: finder,
);

Finder _inIva(Finder finder) => find.descendant(
  of: find.byKey(CobaltoEstimateView.ivaKey),
  matching: finder,
);

Finder _inCard(String code, Finder finder) =>
    find.descendant(of: find.byKey(ValueKey('regime-$code')), matching: finder);

/// The blocks of the Cobalto estimate, in reading order, unwrapped from
/// their screen-reader containers.
List<Widget> _blocks(WidgetTester tester) => [
  for (final block
      in tester
          .widget<Column>(find.byKey(CobaltoEstimateView.blocksKey))
          .children)
    (block as Semantics).child!,
];

/// Two regimes, 612 and 626, each contributing IVA: the server nets the
/// month's IVA into one figure.
TaxpayerEstimate _multiRegime() => estimateFrom(
  estimateJson(
    isrCents: 45096,
    ivaCents: 250000,
    regimes: [
      regimeJson(
        '612',
        name: 'Actividades Empresariales y Profesionales',
        isrCents: 15096,
      ),
      regimeJson(
        '626',
        name: 'Régimen Simplificado de Confianza',
        isrCents: 30000,
        iva: const {
          'charged_collected_cents': 160000,
          'creditable_paid_cents': 0,
          'withheld_from_taxpayer_cents': 0,
          'definitive_excluded_cents': 0,
        },
      ),
    ],
    totalsIvaComponents: taxpayerIvaComponents(
      charged: 640000,
      creditable: 160000,
      withheld: 106667,
    ),
  ),
);

void main() {
  late EstimateHarness harness;

  setUp(() => harness = EstimateHarness());

  group('DetalleEstimado (RD-7.1), flag ON', () {
    testWidgets('the Cobalto header, total, due date and legend', (
      tester,
    ) async {
      await harness.pump(tester, redesign: true);

      expect(find.text('Cómo se calcula'), findsOneWidget);
      expect(find.text('Estimado del mes'), findsNothing);
      expect(find.byType(AppBar), findsNothing);
      await _reveal(tester, find.byKey(CobaltoEstimateView.totalKey));
      expect(_inTotal(find.text('Total a pagar')), findsOneWidget);
      expect(
        _inTotal(find.textContaining('Vence el 17 de abril de 2026')),
        findsOneWidget,
      );
      expect(
        _inTotal(find.textContaining('Fecha sujeta a confirmación.')),
        findsOneWidget,
      );
      expect(find.text(legendText), findsOneWidget);
    });

    testWidgets('the legend is the next block after the total', (tester) async {
      await harness.pump(tester, redesign: true);

      final blocks = _blocks(tester);
      final total = blocks.indexWhere(
        (b) => b.key == CobaltoEstimateView.totalKey,
      );
      expect(total, isNonNegative);
      expect(blocks[total + 1], isA<EstimateLegend>());
    });

    testWidgets('every total is a server field, even when the parts '
        'do not add up to it', (tester) async {
      await harness.pump(
        tester,
        redesign: true,
        reply: estimateFrom(
          estimateJson(
            // ISR 150.96 + IVA 2,133.33 would be 2,284.29.
            totalPayableCents: 999999,
            totalsIvaComponents: taxpayerIvaComponents(
              charged: 100000,
              creditable: 10000,
            ),
          ),
        ),
      );
      await _reveal(tester, find.byKey(CobaltoEstimateView.totalKey));

      expect(_inTotal(find.textContaining(r'$9,999')), findsOneWidget);
      expect(find.textContaining(r'$2,284'), findsNothing);
      expect(_inTotal(find.textContaining(r'$150.96')), findsOneWidget);
      expect(_inTotal(find.textContaining(r'$2,133.33')), findsOneWidget);
      // The IVA equation ends in totals.iva, not 1,000.00 − 100.00.
      expect(_inIva(find.text(r'$2,133.33')), findsOneWidget);
      expect(_inIva(find.text(r'$900.00')), findsNothing);
    });

    testWidgets('multi-regime: one card per regime and one taxpayer IVA', (
      tester,
    ) async {
      await harness.pump(tester, redesign: true, reply: _multiRegime());

      expect(
        _inCard('612', find.text('Actividades Empresariales y Profesionales')),
        findsOneWidget,
      );
      expect(_inCard('612', find.text(r'$150.96')), findsOneWidget);
      await _reveal(tester, find.byKey(const ValueKey('regime-626')));
      expect(_inCard('626', find.text(r'$300.00')), findsOneWidget);
      await _reveal(tester, find.byKey(CobaltoEstimateView.ivaKey));
      expect(_inIva(find.text('IVA del mes')), findsOneWidget);
      expect(_inIva(find.text(r'$6,400.00')), findsOneWidget);
      expect(_inIva(find.text('IVA que te retuvieron')), findsOneWidget);
      expect(_inIva(find.text(r'$2,500.00')), findsOneWidget);
      expect(
        _inIva(find.textContaining('IVA consolidado de 2 regímenes')),
        findsOneWidget,
      );
      await _reveal(tester, find.byKey(CobaltoEstimateView.totalKey));
      expect(_inTotal(find.textContaining(r'$450.96')), findsOneWidget);
    });

    testWidgets('an older server without taxpayer IVA components draws no '
        'equation', (tester) async {
      await harness.pump(tester, redesign: true);

      expect(find.byKey(CobaltoEstimateView.ivaKey), findsNothing);
    });

    testWidgets('incomplete: the badge, every figure marked and the way to '
        'the data', (tester) async {
      await harness.pump(
        tester,
        redesign: true,
        reply: estimateFrom(
          estimateJson(
            regimes: [
              regimeJson(
                '612',
                status: 'incomplete',
                isrCents: 15096,
                missingInputs: [
                  {
                    'key': 'prior_provisional_payments',
                    'label': 'Pagos provisionales anteriores del ejercicio',
                    'months': ['2026-01', '2026-02'],
                  },
                ],
              ),
            ],
            totalsIvaComponents: taxpayerIvaComponents(
              charged: 480000,
              creditable: 160000,
            ),
          ),
        ),
      );

      expect(_inCard('612', find.text('Incompleto')), findsOneWidget);
      expect(_inCard('612', find.text('Falta:')), findsOneWidget);
      expect(_inCard('612', find.textContaining('(incompleto)')), findsWidgets);
      await _reveal(tester, find.byKey(CobaltoEstimateView.ivaKey));
      expect(_inIva(find.text('IVA a pagar (incompleto)')), findsOneWidget);
      await _reveal(tester, find.byKey(CobaltoEstimateView.totalKey));
      expect(_inTotal(find.text('Incompleto')), findsOneWidget);
      expect(_inTotal(find.text('ISR (incompleto)')), findsOneWidget);
      expect(_inTotal(find.text('IVA (incompleto)')), findsOneWidget);
    });

    testWidgets('a regime opens its breakdown', (tester) async {
      await harness.pump(tester, redesign: true);

      await _reveal(tester, find.text('Ver cálculo paso a paso'));
      await tester.tap(find.text('Ver cálculo paso a paso'));
      await tester.pumpAndSettle();

      expect(
        harness.location,
        TaxEngineRoutes.breakdown(fixtureTaxpayerId, '2026-03', '612'),
      );
    });

    testWidgets('loading shows the skeleton, then the estimate', (
      tester,
    ) async {
      final pending = Completer<TaxpayerEstimate>();
      harness.repository.replies.add(pending);
      await harness.pump(tester, redesign: true, location: null);
      unawaited(
        harness.container
            .read(appRouterProvider)
            .push<void>(TaxEngineRoutes.estimate),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Cómo se calcula'), findsOneWidget);
      expect(find.byKey(const ValueKey('estimate-skeleton')), findsOneWidget);
      expect(find.byKey(CobaltoEstimateView.totalKey), findsNothing);

      pending.complete(estimateFrom(completeEstimateJson));
      await tester.pumpAndSettle();
      expect(find.byKey(CobaltoEstimateView.blocksKey), findsOneWidget);
    });

    testWidgets('an unreachable server offers a retry that reads again', (
      tester,
    ) async {
      harness.repository.replies.add(const ApiUnreachable());
      await harness.pump(tester, redesign: true);

      expect(find.text('Reintentar'), findsOneWidget);
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();

      expect(harness.repository.calls, hasLength(2));
      expect(find.byKey(CobaltoEstimateView.blocksKey), findsOneWidget);
    });

    testWidgets('a11y: the header is a heading, the total one phrase', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await harness.pump(tester, redesign: true);
      await _reveal(tester, find.byKey(CobaltoEstimateView.totalKey));

      expect(
        tester.getSemantics(find.text('Cómo se calcula')),
        matchesSemantics(label: 'Cómo se calcula', isHeader: true),
      );
      expect(
        find.bySemanticsLabel(
          RegExp(r'^Total a pagar: 2,284 pesos con 29 centavos$'),
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Regresar'), findsOneWidget);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      semantics.dispose();
    });

    testWidgets('dark: meets the contrast guideline', (tester) async {
      await harness.pump(tester, redesign: true, brightness: Brightness.dark);

      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  });

  group('DetalleEstimado, flag OFF', () {
    testWidgets('the old screen, unchanged', (tester) async {
      await harness.pump(tester);

      expect(find.text('Estimado del mes'), findsOneWidget);
      expect(find.byKey(const ValueKey('estimate-totals')), findsOneWidget);
      expect(find.byKey(CobaltoEstimateView.blocksKey), findsNothing);
      expect(find.text('Cómo se calcula'), findsNothing);
    });
  });
}
