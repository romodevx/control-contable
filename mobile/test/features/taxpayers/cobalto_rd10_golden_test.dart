import 'package:control_contable/core/config/app_config.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/session/refresh_token_store.dart';
import 'package:control_contable/core/time/clock.dart';
import 'package:control_contable/features/auth/application/pending_sign_up.dart';
import 'package:control_contable/features/auth/data/auth_repository.dart';
import 'package:control_contable/features/auth/presentation/login_screen.dart';
import 'package:control_contable/features/auth/presentation/register_screen.dart';
import 'package:control_contable/features/auth/presentation/verify_email_screen.dart';
import 'package:control_contable/features/taxpayers/application/client_id.dart';
import 'package:control_contable/features/taxpayers/data/active_taxpayer_store.dart';
import 'package:control_contable/features/taxpayers/data/taxpayers_repository.dart';
import 'package:control_contable/features/taxpayers/presentation/onboarding_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';
import '../../helpers/pump_app.dart' show testConfig;
import '../../helpers/session_fakes.dart';
import '../../helpers/synthetic_password.dart';
import '../auth/auth_fakes.dart';
import 'pump_onboarding.dart';
import 'taxpayers_fakes.dart';

/// The modules of the RD-10 screens: the redesign and the Giro shell.
const Set<AppModule> _cobalto = {
  AppModule.auth,
  AppModule.taxpayers,
  AppModule.redesignCobalto,
  AppModule.activity,
};

/// What a screen needs once pumped to reach the state the golden draws.
typedef _Reach = Future<void> Function(WidgetTester tester);

Future<void> _none(WidgetTester tester) async {}

Future<void> _startSignUp(WidgetTester tester) async {
  ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
      .read(pendingSignUpProvider.notifier)
      .start(
        SignUpDraft(
          email: 'mariana.lopez@correo.mx',
          password: syntheticPassword(),
          name: 'Mariana',
        ),
      );
  await tester.pumpAndSettle();
}

Future<void> _toGiro(WidgetTester tester) => tapText(tester, 'Persona física');

Future<void> _toIdentity(WidgetTester tester) async {
  await _toGiro(tester);
  await tapText(tester, 'Omitir por ahora');
}

Future<void> _toRegimes(WidgetTester tester) async {
  await _toIdentity(tester);
  await typeInto(tester, 'Nombre para identificarlo', 'Mariana López');
  await typeInto(tester, 'RFC', 'GOMA800101AB6');
  await tapText(tester, 'Siguiente');
  await tester.pumpAndSettle();
}

/// The RD-10 screens and how each reaches the state drawn.
final Map<String, (Widget Function(), _Reach)> _screens = {
  'login': (() => const LoginScreen(), _none),
  'registro': (() => const RegisterScreen(), _none),
  'verificar_correo': (() => const VerifyEmailScreen(), _startSignUp),
  'alta': (() => const OnboardingScreen(), _none),
  'giro': (() => const OnboardingScreen(), _toGiro),
  'identidad': (() => const OnboardingScreen(), _toIdentity),
  'regimenes': (() => const OnboardingScreen(), _toRegimes),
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

const Key _screenKey = ValueKey('rd10-screen');

Future<void> _pump(
  WidgetTester tester,
  String screen,
  GoldenCase golden,
) async {
  final (build, reach) = _screens[screen]!;
  // A fresh tree: the same screen type would otherwise keep its state.
  await tester.pumpWidget(const SizedBox.shrink());
  await pumpGolden(
    tester,
    build(),
    golden,
    wrap: (child) => RepaintBoundary(key: _screenKey, child: child),
    overrides: [
      appConfigProvider.overrideWithValue(testConfig),
      refreshTokenStoreProvider.overrideWithValue(InMemoryRefreshTokenStore()),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
      taxpayersRepositoryProvider.overrideWithValue(FakeTaxpayersRepository()),
      clientIdProvider.overrideWithValue(() => testClientId),
      clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 20, 18)),
      activeTaxpayerStoreProvider.overrideWithValue(
        InMemoryActiveTaxpayerStore(),
      ),
    ],
  );
  await reach(tester);
}

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('every RD-10 screen renders without overflow at 1.3× and 2×', (
    tester,
  ) async {
    for (final screen in _screens.keys) {
      for (final scale in [1.3, 2.0]) {
        await _pump(tester, screen, _cell(screen, textScale: scale));

        expect(tester.takeException(), isNull, reason: '$screen ×$scale');
      }
    }
  });

  for (final (screen, golden) in _goldens) {
    testWidgets(
      'RD-10 golden [${golden.name}]',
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
