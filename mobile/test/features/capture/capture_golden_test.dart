import 'package:control_contable/api/generated/models/payment_method.dart';
import 'package:control_contable/core/config/app_config.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/session/refresh_token_store.dart';
import 'package:control_contable/core/time/clock.dart';
import 'package:control_contable/features/expenses/data/expenses_repository.dart';
import 'package:control_contable/features/expenses/presentation/cobalto/expense_detail_screen.dart';
import 'package:control_contable/features/expenses/presentation/expense_form_screen.dart';
import 'package:control_contable/features/incomes/data/incomes_repository.dart';
import 'package:control_contable/features/incomes/presentation/income_form_screen.dart';
import 'package:control_contable/features/taxpayers/application/client_id.dart';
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

/// The capture screens' modules with the redesign on.
const Set<AppModule> _cobalto = {
  AppModule.taxpayers,
  AppModule.incomes,
  AppModule.expenses,
  AppModule.redesignCobalto,
};

/// The Cobalto screens of RD-5, each drawn from synthetic data.
final Map<String, Widget Function()> _screens = {
  'income_form': () => const IncomeFormScreen(),
  'expense_form': () => const ExpenseFormScreen(),
  'expense_detail': () => ExpenseDetailScreen(
    expenseId: 'e-golden',
    initial: expense(
      id: 'e-golden',
      paidOn: '2026-10-08',
      description: 'Papelería Lumen',
      amountCents: 125000,
      ivaCents: 20000,
      totalCents: 145000,
      paymentMethod: PaymentMethod.cardCredit,
      cfdiUuid: '6F1A2B3C-0000-4000-8000-000000000001',
    ),
  ),
};

/// One golden cell of [screen].
GoldenCase _cell(
  String screen, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) {
  final scale = textScale.toString().replaceAll('.', '_');
  return (
    name: '$screen, ${brightness.name}, text ×$textScale',
    fileName: '${screen}_${brightness.name}_x$scale',
    brightness: brightness,
    textScale: textScale,
    enabled: _cobalto,
  );
}

/// Every golden: each screen light and dark at 1×, light at 1.3×.
final List<(String, GoldenCase)> _goldens = [
  for (final screen in _screens.keys) ...[
    (screen, _cell(screen)),
    (screen, _cell(screen, brightness: Brightness.dark)),
    (screen, _cell(screen, textScale: 1.3)),
  ],
];

/// The whole screen each golden captures.
const Key _screenKey = ValueKey('capture-screen');

Future<void> _pump(WidgetTester tester, String screen, GoldenCase golden) {
  final taxpayers = FakeTaxpayersRepository();
  taxpayers.taxpayers.add(
    taxpayer(displayName: 'Mariana López', regimes: [heldRegime('612')]),
  );
  return pumpGolden(
    tester,
    _screens[screen]!(),
    golden,
    wrap: (child) => RepaintBoundary(key: _screenKey, child: child),
    overrides: [
      appConfigProvider.overrideWithValue(testConfig),
      refreshTokenStoreProvider.overrideWithValue(InMemoryRefreshTokenStore()),
      taxpayersRepositoryProvider.overrideWithValue(taxpayers),
      incomesRepositoryProvider.overrideWithValue(FakeIncomesRepository()),
      expensesRepositoryProvider.overrideWithValue(FakeExpensesRepository()),
      clientIdProvider.overrideWithValue(
        () => 'cccccccc-0000-4000-8000-000000000001',
      ),
      clockProvider.overrideWithValue(() => DateTime.utc(2026, 10, 13, 18)),
      activeTaxpayerStoreProvider.overrideWithValue(
        InMemoryActiveTaxpayerStore(),
      ),
    ],
  );
}

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('every capture screen renders without overflow at 1.3× and '
      '2×', (tester) async {
    for (final screen in _screens.keys) {
      for (final scale in [1.3, 2.0]) {
        await _pump(tester, screen, _cell(screen, textScale: scale));

        expect(tester.takeException(), isNull, reason: '$screen ×$scale');
      }
    }
  });

  for (final (screen, golden) in _goldens) {
    testWidgets(
      'capture golden [${golden.name}]',
      skip: goldenSkipReason != null,
      (tester) async {
        await _pump(tester, screen, golden);

        await expectLater(
          find.byKey(_screenKey),
          matchesGoldenFile('goldens/${golden.fileName}.png'),
        );
      },
    );
  }
}
