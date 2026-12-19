import 'package:control_contable/core/config/app_config.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/session/refresh_token_store.dart';
import 'package:control_contable/core/time/clock.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:control_contable/features/taxpayers/application/client_id.dart';
import 'package:control_contable/features/taxpayers/data/active_taxpayer_store.dart';
import 'package:control_contable/features/taxpayers/data/economic_activity_repository.dart';
import 'package:control_contable/features/taxpayers/data/taxpayers_repository.dart';
import 'package:control_contable/features/taxpayers/presentation/activity_picker.dart';
import 'package:control_contable/features/taxpayers/presentation/activity_step.dart';
import 'package:control_contable/features/taxpayers/presentation/onboarding_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';
import '../../helpers/pump_app.dart' show testConfig;
import '../../helpers/session_fakes.dart';
import 'activity_fakes.dart';
import 'pump_onboarding.dart';
import 'taxpayers_fakes.dart';

/// The modules of the LG-2.5 screens: the redesign, the activity and AI.
const Set<AppModule> _modules = {
  AppModule.taxpayers,
  AppModule.redesignCobalto,
  AppModule.activity,
  AppModule.aiAssist,
};

const Key _screenKey = ValueKey('lg25-screen');

/// The Giro with the AI chips and a chosen activity.
Future<void> _toGiroWithChips(WidgetTester tester) async {
  await tapText(tester, 'Persona física');
  final description = find.descendant(
    of: find.byType(ActivityStep),
    matching: find.byType(TextField),
  );
  await tester.enterText(description.first, 'Diseño gráfico para negocios');
  await tester.pumpAndSettle();
  await tapText(tester, 'Sugerir con IA');
  await tapText(tester, 'Diseño de marca');
}

/// The catalog picker opened from the Giro, its first page loaded.
Future<void> _toPicker(WidgetTester tester) async {
  await tapText(tester, 'Persona física');
  await tapText(tester, 'Buscar en el catálogo del SAT');
}

/// The LG-2.5 goldens: each one in light and dark at 1×, and what to
/// match (the screen, or the picker sheet's route on top of it).
final Map<String, (Future<void> Function(WidgetTester), Finder Function())>
_screens = {
  'giro_ai': (_toGiroWithChips, () => find.byKey(_screenKey)),
  'activity_picker': (_toPicker, () => find.byType(ActivityPicker)),
};

GoldenCase _cell(String screen, Brightness brightness) => (
  name: '$screen, ${brightness.name}, text ×1',
  fileName: '${screen}_${brightness.name}_x1_0',
  brightness: brightness,
  textScale: 1,
  enabled: _modules,
);

Future<void> _pump(WidgetTester tester, GoldenCase golden) async {
  await pumpGolden(
    tester,
    const OnboardingScreen(),
    golden,
    wrap: (child) => RepaintBoundary(key: _screenKey, child: child),
    overrides: [
      appConfigProvider.overrideWithValue(testConfig),
      refreshTokenStoreProvider.overrideWithValue(InMemoryRefreshTokenStore()),
      taxpayersRepositoryProvider.overrideWithValue(FakeTaxpayersRepository()),
      economicActivityRepositoryProvider.overrideWithValue(
        FakeEconomicActivityRepository(),
      ),
      aiAssistRepositoryProvider.overrideWithValue(FakeConsentAiRepository()),
      clientIdProvider.overrideWithValue(() => testClientId),
      clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 20, 18)),
      activeTaxpayerStoreProvider.overrideWithValue(
        InMemoryActiveTaxpayerStore(),
      ),
    ],
  );
}

void main() {
  setUpAll(loadGoldenFonts);

  for (final MapEntry(key: screen, value: (reach, target))
      in _screens.entries) {
    for (final brightness in Brightness.values) {
      final golden = _cell(screen, brightness);
      testWidgets(
        'LG-2.5 golden [${golden.name}]',
        skip: goldenSkipReason != null,
        (tester) async {
          await _pump(tester, golden);
          await reach(tester);

          await expectLater(
            target(),
            matchesGoldenFile('goldens/${golden.fileName}.png'),
          );
        },
      );
    }
  }
}
