import 'package:control_contable/api/generated/models/counterparty_kind.dart';
import 'package:control_contable/core/config/app_config.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/core/session/refresh_token_store.dart';
import 'package:control_contable/core/time/clock.dart';
import 'package:control_contable/core/widgets/cobalto/bottom_nav.dart';
import 'package:control_contable/features/expenses/data/expenses_repository.dart';
import 'package:control_contable/features/home/presentation/cobalto/movements_tab.dart';
import 'package:control_contable/features/incomes/data/incomes_repository.dart';
import 'package:control_contable/features/taxpayers/data/active_taxpayer_store.dart';
import 'package:control_contable/features/taxpayers/data/taxpayers_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';
import '../../helpers/pump_app.dart' show testConfig;
import '../../helpers/session_fakes.dart';
import '../expenses/expenses_fakes.dart';
import '../incomes/incomes_fakes.dart';
import '../taxpayers/taxpayers_fakes.dart';

/// The tab's modules with the redesign on.
const Set<AppModule> _cobalto = {
  AppModule.taxpayers,
  AppModule.incomes,
  AppModule.expenses,
  AppModule.redesignCobalto,
};

/// One golden cell of Movimientos.
GoldenCase _cell(
  String state, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) {
  final scale = textScale.toString().replaceAll('.', '_');
  return (
    name: '$state, ${brightness.name}, text ×$textScale',
    fileName: 'movements_${state}_${brightness.name}_x$scale',
    brightness: brightness,
    textScale: textScale,
    enabled: _cobalto,
  );
}

/// What a golden scripts: the servers' records and failures, and the
/// filter tapped once the tab is up.
typedef _Scenario = ({bool seeded, bool incomesFail, String? filter});

/// The artboard's month, synthetic: three incomes, three expenses, today
/// being 2026-10-13.
void _seed(FakeIncomesRepository incomes, FakeExpensesRepository expenses) {
  incomes.incomes.addAll([
    income(
      collectedOn: '2026-10-13',
      description: 'Honorarios diseño web',
      amountCents: 1800000,
      cfdiUuid: '6f1a2b3c-0000-4000-8000-000000000001',
    ),
    income(
      collectedOn: '2026-10-08',
      description: 'Asesoría de marca',
      amountCents: 950000,
      counterpartyKind: CounterpartyKind.pfWithActivity,
    ),
    income(
      // Collected on 2026-10-05, the fixture's default.
      description: 'Mantenimiento web',
      amountCents: 600000,
    ),
  ]);
  expenses.expenses.addAll([
    expense(
      paidOn: '2026-10-13',
      description: 'Papelería Lumen',
      amountCents: 145000,
    ),
    expense(
      paidOn: '2026-10-08',
      description: 'Internet y teléfono',
      amountCents: 68900,
    ),
    expense(
      paidOn: '2026-10-08',
      description: 'Gasolina',
      amountCents: 95000,
      hasCfdi: false,
      deductible: false,
    ),
  ]);
}

final Map<String, _Scenario> _scenarios = {
  'todos': (seeded: true, incomesFail: false, filter: null),
  'ingresos': (seeded: true, incomesFail: false, filter: 'Ingresos'),
  'gastos': (seeded: true, incomesFail: false, filter: 'Gastos'),
  'empty': (seeded: false, incomesFail: false, filter: null),
  'error': (seeded: true, incomesFail: true, filter: null),
};

/// Every golden: each scenario light at 1×, Todos dark and at 1.3×.
final List<(String, GoldenCase)> _goldens = [
  for (final state in _scenarios.keys) (state, _cell(state)),
  ('todos', _cell('todos', brightness: Brightness.dark)),
  ('todos', _cell('todos', textScale: 1.3)),
];

/// The whole screen each golden captures.
const Key _screenKey = ValueKey('movements-screen');

/// The tab as the shell shows it: over the bottom nav.
Widget _inShell(Widget tab) => RepaintBoundary(
  key: _screenKey,
  child: Scaffold(
    body: tab,
    bottomNavigationBar: CobaltoBottomNav(
      selected: CobaltoNavSlot.movimientos,
      onSelected: (_) {},
    ),
  ),
);

Future<void> _pump(
  WidgetTester tester,
  _Scenario scenario,
  GoldenCase golden,
) async {
  final taxpayers = FakeTaxpayersRepository();
  taxpayers.taxpayers.add(
    taxpayer(displayName: 'Mariana López', regimes: [heldRegime('612')]),
  );
  final incomes = FakeIncomesRepository();
  final expenses = FakeExpensesRepository();
  if (scenario.seeded) _seed(incomes, expenses);
  if (scenario.incomesFail) incomes.failNext['list'] = const ApiUnreachable();
  await pumpGolden(
    tester,
    const MovementsTab(),
    golden,
    wrap: _inShell,
    overrides: [
      appConfigProvider.overrideWithValue(testConfig),
      refreshTokenStoreProvider.overrideWithValue(InMemoryRefreshTokenStore()),
      taxpayersRepositoryProvider.overrideWithValue(taxpayers),
      incomesRepositoryProvider.overrideWithValue(incomes),
      expensesRepositoryProvider.overrideWithValue(expenses),
      clockProvider.overrideWithValue(() => DateTime.utc(2026, 10, 13, 18)),
      activeTaxpayerStoreProvider.overrideWithValue(
        InMemoryActiveTaxpayerStore(),
      ),
    ],
  );
  if (scenario.filter case final filter?) {
    await tester.tap(find.text(filter));
    await tester.pumpAndSettle();
  }
}

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('every state renders without overflow at 1.3× and 2×', (
    tester,
  ) async {
    for (final state in _scenarios.keys) {
      for (final scale in [1.3, 2.0]) {
        await _pump(tester, _scenarios[state]!, _cell(state, textScale: scale));

        expect(tester.takeException(), isNull, reason: '$state ×$scale');
        expect(find.text('Movimientos'), findsWidgets);
      }
    }
  });

  for (final (state, golden) in _goldens) {
    testWidgets(
      'movements golden [${golden.name}]',
      skip: goldenSkipReason != null,
      (tester) async {
        await _pump(tester, _scenarios[state]!, golden);

        await expectLater(
          find.byKey(_screenKey),
          matchesGoldenFile('goldens/${golden.fileName}.png'),
        );
      },
    );
  }
}
