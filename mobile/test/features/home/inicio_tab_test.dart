import 'dart:async';

import 'package:control_contable/api/generated/models/dashboard.dart';
import 'package:control_contable/api/generated/models/taxpayer.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/widgets/cobalto/hero_card.dart';
import 'package:control_contable/core/widgets/cobalto/initials_avatar.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/dashboard/presentation/cobalto/inicio_dashboard.dart';
import 'package:control_contable/features/dashboard/presentation/cobalto/inicio_this_month_slot.dart';
import 'package:control_contable/features/home/presentation/cobalto/inicio_tab.dart';
import 'package:control_contable/features/home/presentation/home_screen.dart';
import 'package:control_contable/features/taxpayers/application/active_taxpayer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/flag_variants.dart';
import '../dashboard/dashboard_fixtures.dart';
import '../dashboard/pump_dashboard.dart';
import '../tax_engine/estimate_fixtures.dart';
import '../taxpayers/taxpayers_fakes.dart';

/// Home's modules with the redesign on.
const Set<AppModule> _cobalto = {...homeModules, AppModule.redesignCobalto};

const String _validate = 'Valídalo con tu contador antes de pagar.';

/// A tall phone, so the whole tab is built without scrolling.
void _tall(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(400, 3000)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

double _top(WidgetTester tester, Finder finder) =>
    tester.getTopLeft(finder.first).dy;

double _bottom(WidgetTester tester, Finder finder) =>
    tester.getBottomLeft(finder.first).dy;

Dashboard _reply({
  bool isEmpty = false,
  Map<String, Object?>? estimate,
  List<Map<String, Object?>>? trend,
  Map<String, Object?>? access,
}) => dashboardFrom(
  dashboardJson(
    isEmpty: isEmpty,
    monthIncome: isEmpty ? 0 : 3000000,
    monthExpense: isEmpty ? 0 : 1000000,
    estimate: estimate,
    trend: trend,
    access: access,
  ),
);

/// The trend with March (the hero's month) at [status].
List<Map<String, Object?>> _trendAt(String status) => threeMonthTrend()
  ..last = trendPointJson(
    '2026-03',
    tax: trendTaxJson(iva: 213333, isr: 15096, status: status),
  );

/// The leaf texts of the hero amount.
List<String> _amount(WidgetTester tester) {
  final rich = tester.widget<RichText>(
    find.descendant(
      of: find.byKey(CobaltoHeroCard.amountKey),
      matching: find.byType(RichText),
    ),
  );
  final leaves = <String>[];
  rich.text.visitChildren((span) {
    if (span is TextSpan && span.text != null) leaves.add(span.text!);
    return true;
  });
  return leaves;
}

Finder _inHero(Finder finder) =>
    find.descendant(of: find.byType(CobaltoHeroCard), matching: finder);

const ValueKey<String> _skeleton = ValueKey('dashboard-skeleton');

const String _unreachable =
    'No hay conexión. Revisa tu internet e inténtalo de nuevo.';

/// Ana's id (the fixtures' default taxpayer) and Beto's.
const String _ana = '0192f0c4-7b1e-7c3a-9d2e-6f1a2b3c4d5e';
const String _beto = '0192f0c4-0000-7000-8000-000000000002';

/// Ana and Beto, both with 612; Ana, the older, is active first.
final List<Taxpayer> _anaAndBeto = [
  taxpayer(regimes: [heldRegime('612')], createdAt: DateTime.utc(2026)),
  taxpayer(
    id: _beto,
    displayName: 'Beto',
    regimes: [heldRegime('612')],
    createdAt: DateTime.utc(2026, 2),
  ),
];

Future<void> _select(
  DashboardHarness harness,
  WidgetTester tester,
  String id,
) async {
  await harness.container.read(activeTaxpayerProvider.notifier).select(id);
  await tester.pumpAndSettle();
}

void main() {
  late DashboardHarness harness;

  setUp(() => harness = DashboardHarness());

  testWidgetsFlagOnOff(
    'Inicio is the Cobalto tab only with the redesign; off, Home is as today',
    AppModule.redesignCobalto,
    (tester, variant) async {
      _tall(tester);
      await harness.pump(tester, modules: variant.enabled);

      expect(
        find.byType(InicioTab),
        variant.isOn ? findsOneWidget : findsNothing,
      );
      expect(
        find.byType(HomeScreen),
        variant.isOn ? findsNothing : findsOneWidget,
      );
      expect(
        find.byType(CobaltoHeroCard),
        variant.isOn ? findsOneWidget : findsNothing,
      );
      expect(
        find.byKey(const ValueKey('dashboard-hero')),
        variant.isOn ? findsNothing : findsOneWidget,
      );
    },
    base: homeModules,
  );

  testWidgets('without module_dashboard, Inicio keeps the previous home', (
    tester,
  ) async {
    _tall(tester);
    await harness.pump(
      tester,
      modules: {..._cobalto}..remove(AppModule.dashboard),
    );

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(InicioDashboard), findsNothing);
  });

  group('header (RD-3.2)', () {
    testWidgets('names the active taxpayer with initials and masked RFC', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(
        tester,
        modules: _cobalto,
        held: [
          taxpayer(displayName: 'Mariana López', regimes: [heldRegime('612')]),
        ],
      );

      expect(find.text('ML'), findsOneWidget);
      // One shared avatar (RD-11.1), at the Inicio artboard's 40 dp.
      final avatar = find.widgetWithText(CobaltoInitialsAvatar, 'ML');
      expect(avatar, findsOneWidget);
      expect(tester.getSize(avatar), const Size.square(40));
      expect(find.text('Mariana López'), findsOneWidget);
      expect(find.text('GOMA••••••AB6'), findsOneWidget);
      final header = find.bySemanticsLabel(
        'Contribuyente activo: Mariana López. Cambiar',
      );
      expect(header, findsOneWidget);
      expect(
        tester.getSize(header).height,
        greaterThanOrEqualTo(kMinInteractiveDimension),
      );
    });

    testWidgets('tapping it opens the taxpayer switcher', (tester) async {
      _tall(tester);
      await harness.pump(tester, modules: _cobalto);

      await tester.tap(
        find.bySemanticsLabel(
          'Contribuyente activo: Ana. '
          'Cambiar',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsOneWidget);
    });

    testWidgets('the trial banner and the strong CPA banner come first', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(
        tester,
        modules: _cobalto,
        reply: _reply(
          estimate: estimateJson(
            disclaimers: [notTaxAdvice, cpaReviewDisclaimer],
          ),
          access: accessJson(
            access: 'trial',
            daysLeft: 3,
            incomesRemaining: 2,
            expensesRemaining: 5,
          ),
        ),
      );

      final access = find.byKey(const ValueKey('access-banner'));
      final cpa = find.byKey(const ValueKey('cpa-review-banner'));
      expect(
        find.text('Prueba gratuita: quedan 3 días · 2 ingresos y 5 gastos'),
        findsOneWidget,
      );
      expect(_top(tester, access), lessThan(_top(tester, cpa)));
      expect(
        _top(tester, cpa),
        lessThan(_top(tester, find.byType(CobaltoHeroCard))),
      );
    });

    testWidgets('pro, no strong disclaimer: no banners', (tester) async {
      _tall(tester);
      await harness.pump(tester, modules: _cobalto);

      expect(find.byKey(const ValueKey('access-banner')), findsNothing);
      expect(find.byKey(const ValueKey('cpa-review-banner')), findsNothing);
    });
  });

  group('hero (RD-3.3)', () {
    testWidgets('the server total, ISR and IVA; no withholdings line', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(tester, modules: _cobalto);

      expect(_inHero(find.text('A pagar este mes')), findsOneWidget);
      expect(_amount(tester), [r'$2,284', '.29']);
      expect(_inHero(find.text('ISR')), findsOneWidget);
      expect(_inHero(find.text(r'$150.96')), findsOneWidget);
      expect(_inHero(find.text('IVA')), findsOneWidget);
      expect(_inHero(find.text(r'$2,133.33')), findsOneWidget);
      expect(_inHero(find.text('Retenciones a enterar')), findsNothing);
      expect(_inHero(find.text('Incompleto')), findsNothing);
    });

    testWidgets('the total is the server field, never a client sum', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(
        tester,
        modules: _cobalto,
        reply: _reply(estimate: estimateJson(totalPayableCents: 999999)),
      );

      expect(_amount(tester), [r'$9,999', '.99']);
    });

    testWidgets('withholdings to remit: their own line when > 0', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(
        tester,
        modules: _cobalto,
        reply: _reply(estimate: estimateJson(withholdingsToRemitCents: 50000)),
      );

      expect(_inHero(find.text('Retenciones a enterar')), findsOneWidget);
      expect(_inHero(find.text(r'$500.00')), findsOneWidget);
      expect(_amount(tester), [r'$2,784', '.29']);
    });

    testWidgets('saldo a favor reads as such, never as a payment', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(
        tester,
        modules: _cobalto,
        reply: _reply(estimate: estimateJson(ivaCents: -92400)),
      );

      expect(_inHero(find.text('IVA: saldo a favor')), findsOneWidget);
      expect(_inHero(find.text(r'$924.00')), findsOneWidget);
      expect(_amount(tester), [r'$150', '.96']);
    });

    testWidgets('incomplete: "Incompleto" and "Completa tus datos"', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(
        tester,
        modules: _cobalto,
        reply: _reply(
          trend: _trendAt('incomplete'),
          estimate: estimateJson(
            regimes: [regimeJson('612', isrCents: 15096, status: 'incomplete')],
          ),
        ),
      );

      expect(_inHero(find.text('Incompleto')), findsOneWidget);
      expect(
        _inHero(
          find.text(
            'Faltan datos en algún régimen; las cifras usan ceros donde '
            'faltan.',
          ),
        ),
        findsOneWidget,
      );
      // Code 3: no chip reads as a firm figure.
      expect(_inHero(find.text('ISR (incompleto)')), findsOneWidget);
      expect(_inHero(find.text('IVA (incompleto)')), findsOneWidget);
      expect(_inHero(find.text('ISR')), findsNothing);
      await tester.tap(find.byKey(CobaltoHeroCard.detailKey));
      await tester.pumpAndSettle();

      expect(harness.location, '/estimado');
    });

    testWidgets("without the dashboard's legend: the hero, with the "
        "estimate's", (tester) async {
      _tall(tester);
      final json = dashboardJson()..remove('legend');
      await harness.pump(tester, modules: _cobalto, reply: dashboardFrom(json));

      expect(find.byType(CobaltoHeroCard), findsOneWidget);
      expect(_amount(tester), [r'$2,284', '.29']);
      expect(find.text(legendText), findsWidgets);
    });

    testWidgets('"Detalle" opens the estimate', (tester) async {
      _tall(tester);
      await harness.pump(tester, modules: _cobalto);

      expect(
        find.descendant(
          of: find.byKey(CobaltoHeroCard.detailKey),
          matching: find.text('Detalle'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(CobaltoHeroCard.detailKey));
      await tester.pumpAndSettle();

      expect(harness.location, '/estimado');
    });

    testWidgets('the legend with "Valídalo…" is right under the hero', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(tester, modules: _cobalto);

      final legend = find.byType(EstimateLegend);
      expect(legend, findsOneWidget);
      expect(
        find.descendant(of: legend, matching: find.text(legendText)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: legend, matching: find.text(_validate)),
        findsOneWidget,
      );
      final heroBottom = _bottom(tester, find.byType(CobaltoHeroCard));
      expect(_top(tester, legend), greaterThan(heroBottom));
      expect(
        _top(tester, legend) - heroBottom,
        lessThanOrEqualTo(AppSpacing.xl),
      );
    });

    testWidgets('informational: an explanation, no amount, no legend', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(
        tester,
        modules: _cobalto,
        reply: _reply(trend: _trendAt('informational')),
      );

      expect(find.text('Sin impuesto estimado este mes'), findsOneWidget);
      expect(
        find.text('Este régimen es informativo: la app no estima su impuesto'),
        findsOneWidget,
      );
      expect(find.byType(CobaltoHeroCard), findsNothing);
      await tester.tap(find.text('Detalle'));
      await tester.pumpAndSettle();
      expect(harness.location, '/estimado');
    });

    testWidgets('a screen reader hears each amount as one phrase', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      _tall(tester);
      await harness.pump(tester, modules: _cobalto);

      expect(
        find.bySemanticsLabel('A pagar este mes: 2,284 pesos con 29 centavos'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('ISR: 150 pesos con 96 centavos'),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('an older server: "Este mes" keeps the month card', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(tester, modules: _cobalto);

      final slot = find.byType(InicioThisMonthSlot);
      expect(slot, findsOneWidget);
      expect(
        _top(tester, slot),
        greaterThan(_top(tester, find.byType(EstimateLegend))),
      );
      expect(find.byKey(const ValueKey('dashboard-month')), findsOneWidget);
      expect(find.byKey(InicioThisMonthSlot.equationKey), findsNothing);
    });
  });

  group('"Este mes" and the IVA equation (RD-3.4)', () {
    testWidgets("the server's equation and a legend under it", (tester) async {
      _tall(tester);
      await harness.pump(
        tester,
        modules: _cobalto,
        reply: _reply(
          estimate: estimateJson(
            totalsIvaComponents: taxpayerIvaComponents(
              charged: 480000,
              creditable: 160000,
              withheld: 106667,
            ),
          ),
        ),
      );

      final equation = find.byKey(InicioThisMonthSlot.equationKey);
      expect(equation, findsOneWidget);
      Finder inEquation(String text) =>
          find.descendant(of: equation, matching: find.text(text));
      expect(inEquation(r'$4,800.00'), findsOneWidget);
      expect(inEquation(r'$1,600.00'), findsOneWidget);
      expect(inEquation(r'$1,066.67'), findsOneWidget);
      expect(inEquation('IVA a pagar'), findsOneWidget);
      expect(inEquation(r'$2,133.33'), findsOneWidget);
      expect(find.byKey(const ValueKey('dashboard-month')), findsNothing);
      final legends = find.byType(EstimateLegend);
      expect(legends, findsNWidgets(2));
      expect(
        _top(tester, legends.last),
        greaterThan(_bottom(tester, equation)),
      );
    });

    testWidgets('an informational month shows no IVA equation', (tester) async {
      _tall(tester);
      await harness.pump(
        tester,
        modules: _cobalto,
        reply: _reply(
          trend: _trendAt('informational'),
          estimate: estimateJson(
            totalsIvaComponents: taxpayerIvaComponents(
              charged: 480000,
              creditable: 160000,
            ),
          ),
        ),
      );

      expect(
        find.byKey(const ValueKey('inicio-informational')),
        findsOneWidget,
      );
      expect(find.byKey(InicioThisMonthSlot.equationKey), findsNothing);
      expect(find.text(r'$30,000.00'), findsOneWidget);
    });
  });

  group('quick actions and empty state (RD-3.5)', () {
    testWidgets('"Agregar ingreso" and "Agregar gasto" as 48 px tiles', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(tester, modules: _cobalto);

      for (final label in ['Agregar ingreso', 'Agregar gasto']) {
        final tile = find.ancestor(
          of: find.text(label),
          matching: find.byType(InkWell),
        );
        expect(tile, findsOneWidget, reason: label);
        expect(tester.getSize(tile).height, greaterThanOrEqualTo(48));
      }
      expect(find.text('Escanear comprobante'), findsNothing);
    });

    testWidgets('with the AI assistant, scanning replaces "Agregar gasto"', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(tester, modules: {..._cobalto, AppModule.aiAssist});

      expect(find.text('Escanear comprobante'), findsOneWidget);
      expect(find.text('Agregar gasto'), findsNothing);
      await tester.tap(find.text('Escanear comprobante'));
      await tester.pumpAndSettle();
      expect(harness.location, '/gastos/nuevo');
    });

    testWidgets('a quick action opens its form; back, Inicio reloads', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(tester, modules: _cobalto);

      await tester.tap(find.text('Agregar ingreso'));
      await tester.pumpAndSettle();
      expect(harness.location, '/ingresos/nuevo');

      await harness.back(tester);
      expect(harness.repository.calls, hasLength(2));
    });

    testWidgets('read-only: a quick action opens the paywall', (tester) async {
      _tall(tester);
      await harness.pump(
        tester,
        modules: _cobalto,
        reply: _reply(access: accessJson(access: 'read_only')),
      );

      await tester.tap(find.text('Agregar gasto'));
      await tester.pumpAndSettle();

      expect(find.text('Tu cuenta es de solo consulta'), findsOneWidget);
      expect(harness.location, '/');
    });

    testWidgets('no movements: the empty state instead of the hero', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(
        tester,
        modules: _cobalto,
        reply: _reply(isEmpty: true),
      );

      expect(find.text('Aún no tienes movimientos este mes'), findsOneWidget);
      expect(find.byType(CobaltoHeroCard), findsNothing);
      expect(find.byType(InicioThisMonthSlot), findsNothing);
      expect(find.text('Agregar ingreso'), findsOneWidget);
    });
  });

  group('load states (RD-3.6)', () {
    testWidgets('a skeleton while the taxpayer loads, never a figure', (
      tester,
    ) async {
      final gate = Completer<void>();
      harness.taxpayers.listGate = gate;
      _tall(tester);
      await harness.pump(tester, modules: _cobalto, settle: false);
      await tester.pump();

      expect(find.byKey(_skeleton), findsOneWidget);
      expect(find.byType(CobaltoHeroCard), findsNothing);
      expect(harness.repository.calls, isEmpty);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(_skeleton), findsNothing);
      expect(find.byType(CobaltoHeroCard), findsOneWidget);
    });

    testWidgets('a skeleton while the dashboard loads, never a figure', (
      tester,
    ) async {
      final pending = Completer<Dashboard>();
      harness.repository.replies.add(pending);
      _tall(tester);
      await harness.pump(tester, modules: _cobalto, settle: false);
      await tester.pump();

      expect(find.byKey(_skeleton), findsOneWidget);
      expect(find.byType(CobaltoHeroCard), findsNothing);
      expect(find.byType(InicioThisMonthSlot), findsNothing);

      pending.complete(_reply());
      await tester.pumpAndSettle();
      expect(find.byKey(_skeleton), findsNothing);
      expect(find.byType(CobaltoHeroCard), findsOneWidget);
    });

    testWidgets('a failure shows why; "Reintentar" reloads', (tester) async {
      harness.repository.replies.add(const ApiUnreachable());
      _tall(tester);
      await harness.pump(tester, modules: _cobalto);

      expect(find.text(_unreachable), findsOneWidget);
      expect(find.byType(CobaltoHeroCard), findsNothing);
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();

      expect(harness.repository.calls, hasLength(2));
      expect(find.text(_unreachable), findsNothing);
      expect(find.byType(CobaltoHeroCard), findsOneWidget);
    });

    testWidgets('pull to refresh reads the dashboard again', (tester) async {
      // The default 800 × 600 surface: a pull is measured against it.
      await harness.pump(tester, modules: _cobalto);
      harness.repository.replies.add(
        _reply(estimate: estimateJson(totalPayableCents: 999999)),
      );

      await tester.fling(
        find.text('A pagar este mes'),
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();

      expect(harness.repository.calls, hasLength(2));
      expect(_amount(tester), [r'$9,999', '.99']);
    });

    testWidgets('a failed refresh shows the failure, not the old figures, '
        'and throws nothing', (tester) async {
      await harness.pump(tester, modules: _cobalto);
      harness.repository.replies.add(const ApiUnreachable());

      await tester.fling(
        find.text('A pagar este mes'),
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(harness.repository.calls, hasLength(2));
      expect(find.byType(CobaltoHeroCard), findsNothing);
      expect(find.text(_unreachable), findsOneWidget);
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.byType(CobaltoHeroCard), findsOneWidget);
    });
  });

  group('multiple taxpayers (RD-3.6)', () {
    testWidgets("switching shows the other taxpayer's figures, never the "
        "first one's", (tester) async {
      harness.repository.byTaxpayer[_ana] = _reply();
      final betoPending = Completer<Dashboard>();
      _tall(tester);
      await harness.pump(tester, modules: _cobalto, held: _anaAndBeto);
      expect(_amount(tester), [r'$2,284', '.29']);

      harness.repository.byTaxpayer[_beto] = betoPending;
      await harness.container
          .read(activeTaxpayerProvider.notifier)
          .select(_beto);
      await tester.pump();
      await tester.pump();

      // While Beto loads: a skeleton, not Ana's figures.
      expect(find.byKey(_skeleton), findsOneWidget);
      expect(find.byType(CobaltoHeroCard), findsNothing);
      expect(find.text(r'$2,133.33'), findsNothing);

      betoPending.complete(
        _reply(
          estimate: estimateJson(
            totalPayableCents: 999999,
            ivaCents: 77700,
            totalsIvaComponents: taxpayerIvaComponents(
              charged: 100000,
              creditable: 22300,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(harness.repository.calls.last, _beto);
      expect(find.text('Beto'), findsOneWidget);
      expect(_amount(tester), [r'$9,999', '.99']);
      expect(_inHero(find.text(r'$777.00')), findsOneWidget);
      expect(find.text(r'$2,133.33'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(InicioThisMonthSlot.equationKey),
          matching: find.text(r'$1,000.00'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('from one with figures to an empty one and back', (
      tester,
    ) async {
      harness.repository.byTaxpayer[_ana] = _reply();
      harness.repository.byTaxpayer[_beto] = _reply(isEmpty: true);
      _tall(tester);
      await harness.pump(tester, modules: _cobalto, held: _anaAndBeto);
      expect(find.byType(CobaltoHeroCard), findsOneWidget);

      await _select(harness, tester, _beto);

      expect(find.text('Aún no tienes movimientos este mes'), findsOneWidget);
      expect(find.byType(CobaltoHeroCard), findsNothing);
      expect(find.byType(InicioThisMonthSlot), findsNothing);
      expect(find.text(r'$2,133.33'), findsNothing);
      expect(find.text(r'$150.96'), findsNothing);

      await _select(harness, tester, _ana);

      expect(find.text('Aún no tienes movimientos este mes'), findsNothing);
      expect(find.byType(CobaltoHeroCard), findsOneWidget);
      expect(_amount(tester), [r'$2,284', '.29']);
      expect(harness.repository.calls, [_ana, _beto, _ana]);
    });
  });

  for (final brightness in Brightness.values) {
    testWidgets('meets contrast and target guidelines (${brightness.name})', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(tester, modules: _cobalto, brightness: brightness);

      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    });
  }
}
