import 'package:control_contable/core/config/app_config.dart';
import 'package:control_contable/core/purchases/fake_purchases_gateway.dart';
import 'package:control_contable/core/purchases/purchases_gateway.dart';
import 'package:control_contable/core/purchases/rcfake_purchases_gateway.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

PurchasesGateway _gatewayFor(AppConfig config, {String rcfakeUrl = ''}) {
  final container = ProviderContainer(
    overrides: [
      appConfigProvider.overrideWithValue(config),
      rcfakeUrlProvider.overrideWithValue(rcfakeUrl),
    ],
  );
  addTearDown(container.dispose);
  return container.read(purchasesGatewayProvider);
}

void main() {
  test('dev: the in-memory fake', () {
    final gateway = _gatewayFor(AppConfig.resolve(flavor: AppFlavor.dev));

    expect(gateway, isA<FakePurchasesGateway>());
  });

  test('dev with RCFAKE_URL: the fake that drives cmd/rcfake', () {
    final gateway = _gatewayFor(
      AppConfig.resolve(flavor: AppFlavor.dev),
      rcfakeUrl: 'http://localhost:8081',
    );

    expect(gateway, isA<RcFakePurchasesGateway>());
  });

  for (final flavor in [AppFlavor.staging, AppFlavor.prod]) {
    test('${flavor.name}: no store until the SDK adapter (M7-5.5), '
        'whatever RCFAKE_URL says', () {
      final gateway = _gatewayFor(
        AppConfig.resolve(
          flavor: flavor,
          apiBaseUrlOverride: 'https://api.example.mx',
        ),
        rcfakeUrl: 'http://localhost:8081',
      );

      expect(gateway, isA<UnavailablePurchasesGateway>());
    });
  }
}
