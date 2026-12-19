import 'package:control_contable/api/generated/models/taxpayer.dart';
import 'package:control_contable/api/generated/models/taxpayer_estimate.dart';
import 'package:control_contable/core/config/app_config.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/session/refresh_token_store.dart';
import 'package:control_contable/core/time/clock.dart';
import 'package:control_contable/features/tax_engine/data/tax_engine_repository.dart';
import 'package:control_contable/features/tax_engine/presentation/breakdown_screen.dart';
import 'package:control_contable/features/tax_engine/presentation/estimate_screen.dart';
import 'package:control_contable/features/tax_engine/presentation/tax_inputs_screen.dart';
import 'package:control_contable/features/taxpayers/data/active_taxpayer_store.dart';
import 'package:control_contable/features/taxpayers/data/taxpayers_repository.dart';
import 'package:control_contable/features/taxpayers/presentation/settings/regime_options_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';
import '../../helpers/pump_app.dart' show testConfig;
import '../../helpers/session_fakes.dart';
import '../taxpayers/taxpayers_fakes.dart';
import 'breakdown_fixtures.dart';
import 'estimate_fixtures.dart';
import 'pump_estimate.dart';

/// The modules of the RD-7 screens with the redesign on.
const Set<AppModule> _cobalto = {
  AppModule.taxpayers,
  AppModule.taxEngine,
  AppModule.redesignCobalto,
};

/// The taxpayer every screen reads: one 612 regime.
final Taxpayer _ana = taxpayer(
  displayName: 'Mariana López',
  regimes: [
    heldRegime('612', options: {'iva_fully_taxable': true}),
  ],
);

/// The DetalleEstimado artboard's month: ISR $1,875.00 + IVA $5,785.60 =
/// $7,660.60, IVA $7,760.00 − $1,974.40, due 17 January.
final TaxpayerEstimate _artboardEstimate = estimateFrom(
  estimateJson(
    period: '2026-12',
    dueDate: '2027-01-17',
    isrCents: 187500,
    ivaCents: 578560,
    regimes: [
      regimeJson(
        '612',
        name: 'Actividades Empresariales y Profesionales',
        isrCents: 187500,
        iva: const {
          'charged_collected_cents': 776000,
          'creditable_paid_cents': 197440,
          'withheld_from_taxpayer_cents': 0,
          'definitive_excluded_cents': 0,
        },
      ),
    ],
    totalsIvaComponents: taxpayerIvaComponents(
      charged: 776000,
      creditable: 197440,
    ),
  ),
);

/// The RD-7 screens, each drawn from synthetic data.
final Map<String, Widget Function()> _screens = {
  'detalle_estimado': () => const EstimateScreen(),
  'como_se_calcula': () =>
      BreakdownScreen(taxpayerId: _ana.id, period: '2026-03', regime: '612'),
  'datos_del_mes': () =>
      TaxInputsScreen(taxpayerId: _ana.id, regime: '612', fiscalYear: 2026),
  'opciones_regimen': () =>
      RegimeOptionsScreen(taxpayerId: _ana.id, regimeCode: '612'),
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

const Key _screenKey = ValueKey('rd7-screen');

Future<void> _pump(WidgetTester tester, String screen, GoldenCase golden) {
  final taxpayers = FakeTaxpayersRepository();
  taxpayers.taxpayers.add(_ana);
  final taxEngine = FakeTaxEngineRepository()..fallback = _artboardEstimate;
  return pumpGolden(
    tester,
    _screens[screen]!(),
    golden,
    wrap: (child) => RepaintBoundary(key: _screenKey, child: child),
    overrides: [
      appConfigProvider.overrideWithValue(testConfig),
      refreshTokenStoreProvider.overrideWithValue(InMemoryRefreshTokenStore()),
      taxpayersRepositoryProvider.overrideWithValue(taxpayers),
      taxEngineRepositoryProvider.overrideWithValue(taxEngine),
      clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 20, 18)),
      activeTaxpayerStoreProvider.overrideWithValue(
        InMemoryActiveTaxpayerStore(),
      ),
    ],
  );
}

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('every RD-7 screen renders without overflow at 1.3× and 2×', (
    tester,
  ) async {
    for (final screen in _screens.keys) {
      for (final scale in [1.3, 2.0]) {
        await _pump(tester, screen, _cell(screen, textScale: scale));

        expect(tester.takeException(), isNull, reason: '$screen ×$scale');
      }
    }
  });

  testWidgets('the breakdown golden draws the 612 ISR and IVA lines', (
    tester,
  ) async {
    await _pump(tester, 'como_se_calcula', _cell('como_se_calcula'));

    expect(find.byKey(const ValueKey('group-isr')), findsOneWidget);
    expect(find.text(isrConceptOf(1)), findsOneWidget);
  });

  for (final (screen, golden) in _goldens) {
    testWidgets(
      'RD-7 golden [${golden.name}]',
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

/// The concept of ISR line [seq] of the 612 fixture.
String isrConceptOf(int seq) =>
    isrLines612.firstWhere((line) => line['seq'] == seq)['concept']! as String;
