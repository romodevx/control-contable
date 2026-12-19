import 'package:control_contable/api/generated/models/device_platform.dart';
import 'package:control_contable/api/generated/models/taxpayer.dart';
import 'package:control_contable/core/config/app_config.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/session/refresh_token_store.dart';
import 'package:control_contable/core/time/clock.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:control_contable/features/auth/data/auth_repository.dart';
import 'package:control_contable/features/auth/data/profile_repository.dart';
import 'package:control_contable/features/auth/presentation/profile_screen.dart';
import 'package:control_contable/features/home/presentation/cobalto/settings_tab.dart';
import 'package:control_contable/features/reminders/application/push_device.dart';
import 'package:control_contable/features/reminders/application/push_messaging.dart';
import 'package:control_contable/features/reminders/data/installation_store.dart';
import 'package:control_contable/features/reminders/data/reminders_repository.dart';
import 'package:control_contable/features/reminders/domain/push_token.dart';
import 'package:control_contable/features/reminders/presentation/reminders_screen.dart';
import 'package:control_contable/features/tax_engine/data/tax_engine_repository.dart';
import 'package:control_contable/features/taxpayers/data/active_taxpayer_store.dart';
import 'package:control_contable/features/taxpayers/data/taxpayers_repository.dart';
import 'package:control_contable/features/taxpayers/presentation/settings/taxpayer_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';
import '../../helpers/pump_app.dart' show testConfig;
import '../../helpers/session_fakes.dart';
import '../ai_assist/fake_ai_assist_repository.dart';
import '../auth/auth_fakes.dart';
import '../reminders/pump_reminders.dart' show testInstallationId;
import '../reminders/reminders_fakes.dart';
import '../reminders/reminders_fixtures.dart';
import '../tax_engine/pump_estimate.dart';
import '../taxpayers/taxpayers_fakes.dart';

/// The modules of the RD-9 screens with the redesign on.
const Set<AppModule> _cobalto = {
  AppModule.auth,
  AppModule.taxpayers,
  AppModule.taxEngine,
  AppModule.reminders,
  AppModule.aiAssist,
  AppModule.redesignCobalto,
};

const String _lumenId = '0192f0c4-7b1e-7c3a-9d2e-6f1a2b3c4d99';

/// The Ajustes artboard's people: a 612 persona física and a 601 S.C.
final Taxpayer _mariana = taxpayer(
  displayName: 'Mariana López',
  regimes: [
    heldRegime('612', name: 'Actividades empresariales y profesionales'),
  ],
);
final Taxpayer _lumen = taxpayer(
  id: _lumenId,
  displayName: 'Estudio Lumen S.C.',
  regimes: [heldRegime('601', name: 'General de ley personas morales')],
);

/// The RD-9 screens, each drawn from synthetic data.
final Map<String, Widget Function()> _screens = {
  'ajustes': () => const SettingsTab(),
  'perfil': () => const ProfileScreen(),
  'contribuyentes': () => TaxpayerSettingsScreen(taxpayerId: _mariana.id),
  'recordatorios': () => const RemindersScreen(),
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

const Key _screenKey = ValueKey('rd9-screen');

Future<void> _pump(WidgetTester tester, Widget screen, GoldenCase golden) {
  final taxpayers = FakeTaxpayersRepository()
    ..taxpayers.addAll([_mariana, _lumen]);
  final profile = FakeProfileRepository()
    ..user = sampleUser.copyWith(
      name: 'Mariana López',
      email: 'mariana.lopez@correo.mx',
    );
  final reminders = FakeRemindersRepository()
    ..settings = defaultSettings.copyWith(enabled: true);
  final messaging = FakePushMessaging()..status = PushPermission.granted;
  return pumpGolden(
    tester,
    screen,
    golden,
    wrap: (child) => RepaintBoundary(key: _screenKey, child: child),
    overrides: [
      appConfigProvider.overrideWithValue(testConfig),
      refreshTokenStoreProvider.overrideWithValue(InMemoryRefreshTokenStore()),
      taxpayersRepositoryProvider.overrideWithValue(taxpayers),
      activeTaxpayerStoreProvider.overrideWithValue(
        InMemoryActiveTaxpayerStore(),
      ),
      profileRepositoryProvider.overrideWithValue(profile),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
      aiAssistRepositoryProvider.overrideWithValue(FakeAiAssistRepository()),
      remindersRepositoryProvider.overrideWithValue(reminders),
      pushMessagingProvider.overrideWithValue(messaging),
      installationStoreProvider.overrideWithValue(
        InMemoryInstallationStore(testInstallationId),
      ),
      devicePlatformProvider.overrideWithValue(DevicePlatform.android),
      taxEngineRepositoryProvider.overrideWithValue(FakeTaxEngineRepository()),
      clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 20, 18)),
    ],
  );
}

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('every RD-9 screen renders without overflow at 1.3× and 2×', (
    tester,
  ) async {
    for (final MapEntry(key: name, value: screen) in _screens.entries) {
      for (final scale in [1.3, 2.0]) {
        await _pump(tester, screen(), _cell(name, textScale: scale));

        expect(tester.takeException(), isNull, reason: '$name ×$scale');
      }
    }
  });

  testWidgets('the delete-account dialog fits at 2× text', (tester) async {
    await _pump(tester, const ProfileScreen(), _cell('perfil', textScale: 2));
    await tester.ensureVisible(find.text('Eliminar mi cuenta'));
    await tester.tap(find.text('Eliminar mi cuenta'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (screen, golden) in _goldens) {
    testWidgets(
      'RD-9 golden [${golden.name}]',
      skip: goldenSkipReason != null,
      (tester) async {
        await _pump(tester, _screens[screen]!(), golden);

        await expectLater(
          find.byKey(_screenKey),
          matchesGoldenFile('goldens/${golden.fileName}.png'),
        );
      },
    );
  }
}
