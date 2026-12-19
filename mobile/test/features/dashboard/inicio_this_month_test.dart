import 'package:control_contable/api/generated/models/dashboard_month.dart';
import 'package:control_contable/api/generated/models/taxpayer_estimate.dart';
import 'package:control_contable/api/generated/models/taxpayer_estimate_status.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/dashboard/presentation/cobalto/inicio_this_month_slot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';
import '../tax_engine/estimate_fixtures.dart';

/// The artboard's month: $48,500.00 collected and $12,340.00 paid, before
/// IVA, as the dashboard sends them.
const DashboardMonth _month = DashboardMonth(
  incomeCents: 4850000,
  expenseCents: 1234000,
);

/// An estimate whose `totals.iva` is [iva] and whose taxpayer-level
/// components are [components] (`null`: an older server).
TaxpayerEstimate _estimate({
  int iva = 578560,
  Map<String, Object?>? components,
}) => estimateFrom(
  estimateJson(
    ivaCents: iva,
    isrCents: 187500,
    totalsIvaComponents: components,
  ),
);

/// The artboard's equation: $7,760.00 − $1,974.40 = $5,785.60.
final Map<String, Object?> _artboard = taxpayerIvaComponents(
  charged: 776000,
  creditable: 197440,
);

/// Every variant, by name.
final Map<String, TaxpayerEstimate> _variants = {
  'payable': _estimate(components: _artboard),
  'in_favor': _estimate(
    iva: -92400,
    components: taxpayerIvaComponents(charged: 100000, creditable: 192400),
  ),
  'retained_excluded': _estimate(
    iva: 336893,
    components: taxpayerIvaComponents(
      charged: 776000,
      creditable: 197440,
      withheld: 106667,
      excluded: 135000,
    ),
  ),
};

GoldenCase _cell(
  String state, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) {
  final scale = textScale.toString().replaceAll('.', '_');
  return (
    name: '$state, ${brightness.name}, text ×$textScale',
    fileName: 'this_month_${state}_${brightness.name}_x$scale',
    brightness: brightness,
    textScale: textScale,
    enabled: const {AppModule.redesignCobalto},
  );
}

const Key _screenKey = ValueKey('this-month-screen');

Widget _screen(Widget slot) => RepaintBoundary(
  key: _screenKey,
  child: Scaffold(
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.gutter),
        child: slot,
      ),
    ),
  ),
);

Future<void> _pump(
  WidgetTester tester, {
  TaxpayerEstimate? estimate,
  TaxpayerEstimateStatus status = TaxpayerEstimateStatus.complete,
  DashboardMonth month = _month,
  GoldenCase? golden,
}) => pumpGolden(
  tester,
  InicioThisMonthSlot(
    month: month,
    estimate: estimate,
    status: status,
    legend: legendText,
  ),
  golden ?? _cell('test'),
  wrap: _screen,
);

Finder get _equation => find.byKey(InicioThisMonthSlot.equationKey);

Finder _inEquation(Finder finder) =>
    find.descendant(of: _equation, matching: finder);

void main() {
  setUpAll(loadGoldenFonts);

  group('"Este mes" (RD-3.4)', () {
    testWidgets('payable: cobrado − pagado = a pagar, all from the server', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, estimate: _variants['payable']);

      expect(find.text('Este mes'), findsOneWidget);
      expect(find.text('Ingresos cobrados (sin IVA)'), findsOneWidget);
      expect(find.text(r'$48,500.00'), findsOneWidget);
      expect(find.text('Gastos pagados (sin IVA)'), findsOneWidget);
      expect(find.text(r'$12,340.00'), findsOneWidget);
      expect(find.text('IVA cobrado'), findsOneWidget);
      expect(find.text('IVA pagado (acreditable)'), findsOneWidget);

      expect(_inEquation(find.text('IVA que cobraste')), findsOneWidget);
      expect(_inEquation(find.text(r'$7,760.00')), findsOneWidget);
      expect(
        _inEquation(find.text('IVA que pagaste en gastos')),
        findsOneWidget,
      );
      expect(_inEquation(find.text(r'$1,974.40')), findsOneWidget);
      expect(_inEquation(find.text('IVA a pagar')), findsOneWidget);
      expect(_inEquation(find.text(r'$5,785.60')), findsOneWidget);
      expect(find.text('IVA que te retuvieron'), findsNothing);
      expect(find.textContaining('retención definitiva'), findsNothing);
      expect(find.textContaining('%'), findsNothing);

      expect(
        find.bySemanticsLabel('IVA que cobraste: 7,760 pesos'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'menos IVA que pagaste en gastos: 1,974 pesos con 40 centavos',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'igual a IVA a pagar: 5,785 pesos con 60 centavos',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Ingresos cobrados (sin IVA): 48,500 pesos'),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('the legend sits under the equation', (tester) async {
      await _pump(tester, estimate: _variants['payable']);

      final legend = find.byType(EstimateLegend);
      expect(legend, findsOneWidget);
      expect(find.text(legendText), findsOneWidget);
      expect(
        tester.getTopLeft(legend).dy,
        greaterThan(tester.getBottomLeft(_equation).dy),
      );
    });

    testWidgets('in favor: "IVA a favor" with the absolute amount', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, estimate: _variants['in_favor']);

      expect(_inEquation(find.text('IVA a favor')), findsOneWidget);
      expect(_inEquation(find.text(r'$924.00')), findsOneWidget);
      expect(find.text('IVA a pagar'), findsNothing);
      expect(find.textContaining(r'−$924'), findsNothing);
      expect(
        find.bySemanticsLabel('igual a IVA a favor: 924 pesos'),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('retained IVA adds its line when > 0', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        estimate: _estimate(
          iva: 471893,
          components: taxpayerIvaComponents(
            charged: 776000,
            creditable: 197440,
            withheld: 106667,
          ),
        ),
      );

      expect(_inEquation(find.text('IVA que te retuvieron')), findsOneWidget);
      expect(_inEquation(find.text(r'$1,066.67')), findsOneWidget);
      expect(_inEquation(find.text(r'$4,718.93')), findsOneWidget);
      expect(find.textContaining('retención definitiva'), findsNothing);
      expect(
        find.bySemanticsLabel(
          'menos IVA que te retuvieron: 1,066 pesos con 67 centavos',
        ),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('definitive-excluded IVA adds its line when > 0', (
      tester,
    ) async {
      await _pump(
        tester,
        estimate: _estimate(
          iva: 443560,
          components: taxpayerIvaComponents(
            charged: 776000,
            creditable: 197440,
            excluded: 135000,
          ),
        ),
      );

      expect(
        _inEquation(find.text('IVA ya pagado por retención definitiva')),
        findsOneWidget,
      );
      expect(_inEquation(find.text(r'$1,350.00')), findsOneWidget);
      expect(find.text('IVA que te retuvieron'), findsNothing);
    });

    testWidgets("the result is the server's, even when lines disagree", (
      tester,
    ) async {
      // 1,000.00 − 100.00 would be 900.00; the server says 123.45.
      await _pump(
        tester,
        estimate: _estimate(
          iva: 12345,
          components: taxpayerIvaComponents(charged: 100000, creditable: 10000),
        ),
      );

      expect(_inEquation(find.text(r'$123.45')), findsOneWidget);
      expect(find.text(r'$900.00'), findsNothing);
    });

    testWidgets('an older server without components: the old month card', (
      tester,
    ) async {
      await _pump(tester, estimate: _estimate());

      expect(find.byKey(const ValueKey('dashboard-month')), findsOneWidget);
      expect(_equation, findsNothing);
      expect(find.text('IVA que cobraste'), findsNothing);
      expect(find.text('IVA cobrado'), findsNothing);
    });

    testWidgets('no estimate at all: the old month card', (tester) async {
      await _pump(tester);

      expect(find.byKey(const ValueKey('dashboard-month')), findsOneWidget);
      expect(_equation, findsNothing);
    });

    testWidgets('informational month: the month totals, no IVA figure', (
      tester,
    ) async {
      await _pump(
        tester,
        estimate: _variants['payable'],
        status: TaxpayerEstimateStatus.informational,
      );

      expect(find.text('Este mes'), findsOneWidget);
      expect(find.text(r'$48,500.00'), findsOneWidget);
      expect(find.text(r'$12,340.00'), findsOneWidget);
      expect(_equation, findsNothing);
      expect(find.text('IVA cobrado'), findsNothing);
      expect(find.text(r'$7,760.00'), findsNothing);
      expect(find.text(r'$5,785.60'), findsNothing);
      expect(find.byType(EstimateLegend), findsNothing);
    });

    testWidgets('incomplete: the result and a note say the figures are not '
        'final', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        estimate: _variants['payable'],
        status: TaxpayerEstimateStatus.incomplete,
      );

      expect(
        _inEquation(find.text('IVA a pagar (incompleto)')),
        findsOneWidget,
      );
      expect(_inEquation(find.text('IVA a pagar')), findsNothing);
      expect(
        _inEquation(
          find.text(
            'Faltan datos en algún régimen; las cifras usan ceros donde '
            'faltan.',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'igual a IVA a pagar (incompleto): 5,785 pesos con 60 centavos',
        ),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('an incomplete regime marks it even with a complete status', (
      tester,
    ) async {
      await _pump(
        tester,
        estimate: estimateFrom(
          estimateJson(
            ivaCents: 578560,
            regimes: [regimeJson('612', isrCents: 100, status: 'incomplete')],
            totalsIvaComponents: _artboard,
          ),
        ),
      );

      expect(
        _inEquation(find.text('IVA a pagar (incompleto)')),
        findsOneWidget,
      );
    });

    testWidgets('complete: no incomplete mark', (tester) async {
      await _pump(tester, estimate: _variants['payable']);

      expect(find.textContaining('incompleto'), findsNothing);
      expect(find.textContaining('Faltan datos'), findsNothing);
    });

    testWidgets('a module OFF hides its row, never a computed one', (
      tester,
    ) async {
      await _pump(
        tester,
        estimate: _variants['payable'],
        month: const DashboardMonth(incomeCents: 4850000, expenseCents: null),
      );

      expect(find.text('Ingresos cobrados (sin IVA)'), findsOneWidget);
      expect(find.text('Gastos pagados (sin IVA)'), findsNothing);
      expect(_inEquation(find.text(r'$5,785.60')), findsOneWidget);
    });

    for (final brightness in Brightness.values) {
      testWidgets('meets the contrast guideline (${brightness.name})', (
        tester,
      ) async {
        await _pump(
          tester,
          estimate: _variants['retained_excluded'],
          golden: _cell('test', brightness: brightness),
        );

        await expectLater(tester, meetsGuideline(textContrastGuideline));
      });
    }

    testWidgets('every variant fits at 1.3× and 2× text', (tester) async {
      for (final variant in _variants.keys) {
        for (final scale in [1.3, 2.0]) {
          await _pump(
            tester,
            estimate: _variants[variant],
            golden: _cell(variant, textScale: scale),
          );

          expect(tester.takeException(), isNull, reason: '$variant ×$scale');
        }
      }
    });
  });

  final goldens = <(String, GoldenCase, TaxpayerEstimateStatus)>[
    for (final variant in _variants.keys)
      (variant, _cell(variant), TaxpayerEstimateStatus.complete),
    (
      'payable',
      _cell('payable', brightness: Brightness.dark),
      TaxpayerEstimateStatus.complete,
    ),
    (
      'payable',
      _cell('payable', textScale: 1.3),
      TaxpayerEstimateStatus.complete,
    ),
    ('payable', _cell('incomplete'), TaxpayerEstimateStatus.incomplete),
  ];
  for (final (variant, golden, status) in goldens) {
    testWidgets(
      'this month golden [${golden.name}]',
      skip: goldenSkipReason != null,
      (tester) async {
        await _pump(
          tester,
          estimate: _variants[variant],
          status: status,
          golden: golden,
        );

        await expectLater(
          find.byKey(_screenKey),
          matchesGoldenFile('goldens/${golden.fileName}.png'),
        );
      },
    );
  }
}
