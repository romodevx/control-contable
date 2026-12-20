import 'package:control_contable/core/config/app_config.dart';
import 'package:control_contable/core/purchases/dev_purchases_gateway.dart';
import 'package:control_contable/core/purchases/fake_purchases_gateway.dart';
import 'package:control_contable/core/purchases/purchases_gateway.dart';
import 'package:control_contable/core/purchases/rcfake_purchases_gateway.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

PurchasesGateway _gatewayFor(
  AppConfig config, {
  bool devWiring = false,
  String rcfakeUrl = '',
}) {
  final container = ProviderContainer(
    overrides: [
      appConfigProvider.overrideWithValue(config),
      if (devWiring) ...devPurchasesOverrides,
      rcfakeUrlProvider.overrideWithValue(rcfakeUrl),
    ],
  );
  addTearDown(container.dispose);
  return container.read(purchasesGatewayProvider);
}

void main() {
  test('dev wiring: the in-memory fake', () {
    final gateway = _gatewayFor(
      AppConfig.resolve(flavor: AppFlavor.dev),
      devWiring: true,
    );

    expect(gateway, isA<FakePurchasesGateway>());
  });

  test('dev wiring with RCFAKE_URL: the fake that drives cmd/rcfake', () {
    final gateway = _gatewayFor(
      AppConfig.resolve(flavor: AppFlavor.dev),
      devWiring: true,
      rcfakeUrl: 'http://localhost:8081',
    );

    expect(gateway, isA<RcFakePurchasesGateway>());
  });

  test('without the dev wiring: no store, even in dev', () {
    final gateway = _gatewayFor(AppConfig.resolve(flavor: AppFlavor.dev));

    expect(gateway, isA<UnavailablePurchasesGateway>());
  });

  for (final flavor in [AppFlavor.staging, AppFlavor.prod]) {
    test('${flavor.name}: no store until the SDK adapter (M7-5.5), '
        'even with the dev wiring and RCFAKE_URL', () {
      final gateway = _gatewayFor(
        AppConfig.resolve(
          flavor: flavor,
          apiBaseUrlOverride: 'https://api.example.com',
        ),
        devWiring: true,
        rcfakeUrl: 'http://localhost:8081',
      );

      expect(gateway, isA<UnavailablePurchasesGateway>());
    });
  }
}
