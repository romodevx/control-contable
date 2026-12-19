import 'package:control_contable/api/generated/models/dashboard.dart';
import 'package:control_contable/core/config/app_config.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/session/refresh_token_store.dart';
import 'package:control_contable/core/time/clock.dart';
import 'package:control_contable/core/widgets/cobalto/bottom_nav.dart';
import 'package:control_contable/features/dashboard/data/dashboard_repository.dart';
import 'package:control_contable/features/home/presentation/cobalto/inicio_tab.dart';
import 'package:control_contable/features/taxpayers/application/client_id.dart';
import 'package:control_contable/features/taxpayers/data/active_taxpayer_store.dart';
import 'package:control_contable/features/taxpayers/data/taxpayers_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';
import '../../helpers/pump_app.dart' show testConfig;
import '../../helpers/session_fakes.dart';
import '../dashboard/dashboard_fixtures.dart';
import '../dashboard/pump_dashboard.dart';
import '../tax_engine/estimate_fixtures.dart';
import '../taxpayers/taxpayers_fakes.dart';

/// Home's modules with the redesign on.
const Set<AppModule> _cobalto = {...homeModules, AppModule.redesignCobalto};

/// One golden cell of Inicio (always with the redesign on).
GoldenCase _cell(
  String state, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) {
  final scale = textScale.toString().replaceAll('.', '_');
  return (
    name: '$state, ${brightness.name}, text ×$textScale',
    fileName: 'inicio_${state}_${brightness.name}_x$scale',
    brightness: brightness,
    textScale: textScale,
    enabled: _cobalto,
  );
}

/// The trend with March (the hero's month) at [status].
List<Map<String, Object?>> _trendAt(String status) => threeMonthTrend()
  ..last = trendPointJson(
    '2026-03',
    tax: trendTaxJson(iva: 213333, isr: 15096, status: status),
  );

/// Inicio's figures (artboard): ISR $1,875.00 + IVA $5,785.60, and the
/// IVA equation $7,760.00 − $1,974.40 (RD-3.4), as the server sends them.
Map<String, Object?> _artboard({
  int iva = 578560,
  int withholdings = 0,
  List<Map<String, Object?>> disclaimers = const [notTaxAdvice],
  List<Map<String, Object?>>? regimes,
  Map<String, Object?>? ivaComponents,
}) => estimateJson(
  isrCents: 187500,
  ivaCents: iva,
  withholdingsToRemitCents: withholdings,
  disclaimers: disclaimers,
  regimes: regimes,
  totalsIvaComponents:
      ivaComponents ??
      taxpayerIvaComponents(charged: 776000, creditable: 197440),
);

/// Every state Inicio draws, by name.
final Map<String, Dashboard> _states = {
  'payable': dashboardFrom(dashboardJson(estimate: _artboard())),
  'in_favor': dashboardFrom(
    dashboardJson(
      estimate: _artboard(
        iva: -92400,
        ivaComponents: taxpayerIvaComponents(
          charged: 100000,
          creditable: 192400,
        ),
      ),
    ),
  ),
  'incomplete': dashboardFrom(
    dashboardJson(
      trend: _trendAt('incomplete'),
      estimate: _artboard(
        regimes: [regimeJson('612', isrCents: 187500, status: 'incomplete')],
      ),
    ),
  ),
  'informational': dashboardFrom(
    dashboardJson(trend: _trendAt('informational')),
  ),
  'withholdings': dashboardFrom(
    dashboardJson(estimate: _artboard(withholdings: 106667)),
  ),
  'trial': dashboardFrom(
    dashboardJson(
      estimate: _artboard(),
      access: accessJson(
        access: 'trial',
        daysLeft: 3,
        incomesRemaining: 2,
        expensesRemaining: 5,
      ),
    ),
  ),
  'cpa': dashboardFrom(
    dashboardJson(
      estimate: _artboard(disclaimers: [notTaxAdvice, cpaReviewDisclaimer]),
    ),
  ),
  'empty': dashboardFrom(
    dashboardJson(isEmpty: true, monthIncome: 0, monthExpense: 0),
  ),
};

/// Every golden: each state in light at 1×, and the payable one dark,
/// at 1.3× and at the 200% maximum.
final List<(String, GoldenCase)> _goldens = [
  for (final state in _states.keys) (state, _cell(state)),
  ('payable', _cell('payable', brightness: Brightness.dark)),
  ('payable', _cell('payable', textScale: 1.3)),
  ('payable', _cell('payable', textScale: 2)),
];

/// The whole screen each golden captures.
const Key _screenKey = ValueKey('inicio-screen');

/// Inicio as the shell shows it: over the bottom nav.
Widget _inShell(Widget tab) => RepaintBoundary(
  key: _screenKey,
  child: Scaffold(
    body: tab,
    bottomNavigationBar: CobaltoBottomNav(
      selected: CobaltoNavSlot.inicio,
      onSelected: (_) {},
    ),
  ),
);

Future<void> _pump(WidgetTester tester, Dashboard reply, GoldenCase golden) {
  final taxpayers = FakeTaxpayersRepository();
  taxpayers.taxpayers.add(
    taxpayer(displayName: 'Mariana López', regimes: [heldRegime('612')]),
  );
  final dashboards = FakeDashboardRepository()..fallback = reply;
  return pumpGolden(
    tester,
    const InicioTab(),
    golden,
    wrap: _inShell,
    overrides: [
      appConfigProvider.overrideWithValue(testConfig),
      refreshTokenStoreProvider.overrideWithValue(InMemoryRefreshTokenStore()),
      taxpayersRepositoryProvider.overrideWithValue(taxpayers),
      dashboardRepositoryProvider.overrideWithValue(dashboards),
      clientIdProvider.overrideWithValue(
        () => 'aaaaaaaa-0000-4000-8000-000000000001',
      ),
      clockProvider.overrideWithValue(() => DateTime.utc(2026, 3, 20, 18)),
      activeTaxpayerStoreProvider.overrideWithValue(
        InMemoryActiveTaxpayerStore(),
      ),
    ],
  );
}

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('every state renders without overflow at 1.3× and 2×', (
    tester,
  ) async {
    for (final state in _states.keys) {
      for (final scale in [1.3, 2.0]) {
        await _pump(tester, _states[state]!, _cell(state, textScale: scale));

        expect(tester.takeException(), isNull, reason: '$state ×$scale');
        expect(find.text('Mariana López'), findsOneWidget);
      }
    }
  });

  for (final (state, golden) in _goldens) {
    testWidgets(
      'inicio golden [${golden.name}]',
      skip: goldenSkipReason != null,
      (tester) async {
        await _pump(tester, _states[state]!, golden);

        await expectLater(
          find.byKey(_screenKey),
          matchesGoldenFile('goldens/${golden.fileName}.png'),
        );
      },
    );
  }
}
