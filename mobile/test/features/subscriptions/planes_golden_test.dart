import 'package:control_contable/core/config/app_config.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/purchases/fake_purchases_gateway.dart';
import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/core/purchases/purchases_gateway.dart';
import 'package:control_contable/core/session/refresh_token_store.dart';
import 'package:control_contable/features/auth/data/auth_repository.dart';
import 'package:control_contable/features/auth/data/profile_repository.dart';
import 'package:control_contable/features/subscriptions/data/pending_purchase_store.dart';
import 'package:control_contable/features/subscriptions/data/subscriptions_repository.dart';
import 'package:control_contable/features/subscriptions/presentation/planes_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';
import '../../helpers/pump_app.dart' show testConfig;
import '../../helpers/session_fakes.dart';
import '../auth/auth_fakes.dart';
import 'subscriptions_fakes.dart';

/// The Planes artboard's state: a trial with 7 days left, monthly and
/// yearly in MXN, on Android.
const Set<AppModule> _modules = {
  AppModule.auth,
  AppModule.subscriptions,
  AppModule.redesignCobalto,
};

const Key _screenKey = ValueKey('planes-screen');

GoldenCase _cell(Brightness brightness, double textScale) => (
  name: '${brightness.name}, text ×$textScale',
  fileName: 'planes_${brightness.name}_x${textScale.toStringAsFixed(0)}',
  brightness: brightness,
  textScale: textScale,
  enabled: _modules,
);

Future<void> _pump(WidgetTester tester, GoldenCase golden) async {
  final store = FakePurchasesGateway();
  await pumpGolden(
    tester,
    const PlanesScreen(),
    golden,
    wrap: (child) => RepaintBoundary(key: _screenKey, child: child),
    overrides: [
      appConfigProvider.overrideWithValue(testConfig),
      refreshTokenStoreProvider.overrideWithValue(InMemoryRefreshTokenStore()),
      profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
      authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
      purchasesGatewayProvider.overrideWithValue(store),
      storePlatformProvider.overrideWithValue(StorePlatform.playStore),
      subscriptionsRepositoryProvider.overrideWithValue(
        FakeSubscriptionsRepository(),
      ),
      pendingPurchaseStoreProvider.overrideWithValue(
        InMemoryPendingPurchaseStore(),
      ),
    ],
  );
}

void main() {
  setUpAll(loadGoldenFonts);

  for (final brightness in Brightness.values) {
    for (final scale in goldenTextScales) {
      final golden = _cell(brightness, scale);
      testWidgets(
        'Planes golden [${golden.name}]',
        skip: goldenSkipReason != null,
        (tester) async {
          await _pump(tester, golden);

          expect(tester.takeException(), isNull);
          await expectLater(
            find.byKey(_screenKey),
            matchesGoldenFile('goldens/${golden.fileName}.png'),
          );
        },
      );
    }
  }
}
