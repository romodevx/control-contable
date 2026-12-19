import 'package:control_contable/api/generated/models/annual_computed_section_kind.dart';
import 'package:control_contable/api/generated/models/taxpayer.dart';
import 'package:control_contable/core/config/app_config.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/session/refresh_token_store.dart';
import 'package:control_contable/core/time/clock.dart';
import 'package:control_contable/features/annual/data/annual_inputs_repository.dart';
import 'package:control_contable/features/annual/data/annual_repository.dart';
import 'package:control_contable/features/annual/presentation/annual_breakdown_screen.dart';
import 'package:control_contable/features/annual/presentation/annual_screen.dart';
import 'package:control_contable/features/annual/presentation/filed_payments_screen.dart';
import 'package:control_contable/features/annual/presentation/personal_deduction_form_page.dart';
import 'package:control_contable/features/annual/presentation/personal_deductions_screen.dart';
import 'package:control_contable/features/annual/presentation/salary_statements_screen.dart';
import 'package:control_contable/features/history/data/history_repository.dart';
import 'package:control_contable/features/history/presentation/history_screen.dart';
import 'package:control_contable/features/taxpayers/data/active_taxpayer_store.dart';
import 'package:control_contable/features/taxpayers/data/taxpayers_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';
import '../../helpers/pump_app.dart' show testConfig;
import '../../helpers/session_fakes.dart';
import '../history/history_fixtures.dart';
import '../history/pump_history.dart' show FakeHistoryRepository;
import '../taxpayers/taxpayers_fakes.dart';
import 'annual_inputs_fixtures.dart';
import 'pump_annual.dart' show FakeAnnualRepository;
import 'pump_annual_inputs.dart' show FakeAnnualInputsRepository;

/// The modules of the RD-8 screens with the redesign on.
const Set<AppModule> _cobalto = {
  AppModule.taxpayers,
  AppModule.taxEngine,
  AppModule.history,
  AppModule.annual,
  AppModule.incomes,
  AppModule.expenses,
  AppModule.redesignCobalto,
};

/// The taxpayer every screen reads: one 612 regime.
final Taxpayer _ana = taxpayer(
  displayName: 'Mariana López',
  regimes: [heldRegime('612')],
);

/// The Anual artboard's months (ISR + IVA per month, December current).
const List<int> _artboardCents = [
  612040,
  548000,
  690520,
  721000,
  634080,
  599000,
  748060,
  687000,
  615030,
  792000,
  710550,
  766060,
];

List<Map<String, Object?>> _artboardMonths() => [
  for (var month = 12; month >= 1; month--)
    historyMonthJson(
      '2026-${month.toString().padLeft(2, '0')}',
      isCurrent: month == 12,
      tax: historyTaxJson(isr: 0, iva: _artboardCents[month - 1]),
      dueDate: month == 12
          ? '2027-01-17'
          : '2026-${(month + 1).toString().padLeft(2, '0')}-17',
      viewedAt: month == 10 ? '2026-11-03T17:00:00Z' : null,
      changeReason: month == 10 ? 'records' : null,
    ),
];

/// The RD-8 screens, each drawn from synthetic data.
final Map<String, Widget Function()> _screens = {
  'anual': () => const HistoryScreen(isTab: true),
  'detalle_anual': () => const AnnualScreen(),
  'anual_como_se_calculo': () => AnnualBreakdownScreen(
    taxpayerId: _ana.id,
    fiscalYear: 2026,
    section: AnnualComputedSectionKind.pfArt152,
  ),
  'pagos_presentados': () =>
      FiledPaymentsScreen(taxpayerId: _ana.id, fiscalYear: 2026, regime: '612'),
  'deducciones_personales': () =>
      PersonalDeductionsScreen(taxpayerId: _ana.id, fiscalYear: 2026),
  'nueva_deduccion': () =>
      PersonalDeductionFormPage(taxpayerId: _ana.id, fiscalYear: 2026),
  'constancias_sueldo': () =>
      SalaryStatementsScreen(taxpayerId: _ana.id, fiscalYear: 2026),
};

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

const Key _screenKey = ValueKey('rd8-screen');

Future<void> _pump(WidgetTester tester, String screen, GoldenCase golden) {
  final taxpayers = FakeTaxpayersRepository();
  taxpayers.taxpayers.add(_ana);
  final history = FakeHistoryRepository()
    ..fallback = historyFrom(historyYearJson(months: _artboardMonths()));
  final inputs = FakeAnnualInputsRepository();
  inputs.deductions.addAll([
    deductionJson(),
    deductionJson(id: 'ded-2', amountCents: 85000, paymentMethod: 'cash'),
  ]);
  inputs.statements.add(statementJson(employerLabel: 'Agencia Norte'));
  return pumpGolden(
    tester,
    _screens[screen]!(),
    golden,
    wrap: (child) => RepaintBoundary(key: _screenKey, child: child),
    overrides: [
      appConfigProvider.overrideWithValue(testConfig),
      refreshTokenStoreProvider.overrideWithValue(InMemoryRefreshTokenStore()),
      taxpayersRepositoryProvider.overrideWithValue(taxpayers),
      historyRepositoryProvider.overrideWithValue(history),
      annualRepositoryProvider.overrideWithValue(FakeAnnualRepository()),
      annualInputsRepositoryProvider.overrideWithValue(inputs),
      clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 20, 18)),
      activeTaxpayerStoreProvider.overrideWithValue(
        InMemoryActiveTaxpayerStore(),
      ),
    ],
  );
}

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('every RD-8 screen renders without overflow at 1.3× and 2×', (
    tester,
  ) async {
    for (final screen in _screens.keys) {
      for (final scale in [1.3, 2.0]) {
        await _pump(tester, screen, _cell(screen, textScale: scale));

        expect(tester.takeException(), isNull, reason: '$screen ×$scale');
      }
    }
  });

  testWidgets('the Anual golden draws twelve bars from History', (
    tester,
  ) async {
    await _pump(tester, 'anual', _cell('anual'));

    for (var month = 1; month <= 12; month++) {
      final period = '2026-${month.toString().padLeft(2, '0')}';
      expect(find.byKey(ValueKey('anual-bar-$period')), findsOneWidget);
    }
  });

  for (final (screen, golden) in _goldens) {
    testWidgets(
      'RD-8 golden [${golden.name}]',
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
