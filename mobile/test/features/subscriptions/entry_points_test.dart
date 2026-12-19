import 'package:control_contable/api/generated/models/subscription_state.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/links/url_opener.dart';
import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/core/purchases/purchases_gateway.dart';
import 'package:control_contable/features/auth/auth_routes.dart';
import 'package:control_contable/features/subscriptions/data/subscriptions_repository.dart';
import 'package:control_contable/features/subscriptions/presentation/billing_issue_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';
import '../auth/pump_auth.dart';
import 'subscriptions_fakes.dart';

const String _billing =
    'Hubo un problema con el pago de tu plan. Actualiza tu método de pago '
    'en la tienda para no perder el acceso.';

const String _trialNote = 'Prueba gratis 7 días. Sin tarjeta.';

void main() {
  late AuthHarness harness;
  late FakeSubscriptionsRepository server;
  late List<Uri> opened;

  setUp(() {
    harness = AuthHarness();
    server = FakeSubscriptionsRepository();
    opened = [];
  });

  group('billing-issue banner (M7 Should)', () {
    Future<void> pumpBanner(
      WidgetTester tester, {
      Set<AppModule> modules = const {AppModule.subscriptions},
    }) => pumpGolden(
      tester,
      const Scaffold(body: BillingIssueBanner()),
      (
        name: 'banner',
        fileName: 'unused',
        brightness: Brightness.light,
        textScale: 1,
        enabled: modules,
      ),
      overrides: [
        subscriptionsRepositoryProvider.overrideWithValue(server),
        storePlatformProvider.overrideWithValue(StorePlatform.playStore),
        urlOpenerProvider.overrideWithValue((url) async {
          opened.add(url);
          return true;
        }),
      ],
    );

    for (final state in [
      SubscriptionState.gracePeriod,
      SubscriptionState.billingRetry,
    ]) {
      testWidgets('${state.name}: asks to update the payment method', (
        tester,
      ) async {
        server.status = subscriptionStatus(plan: storePlan(state: state));
        await pumpBanner(tester);

        expect(find.text(_billing), findsOneWidget);

        await tester.tap(find.text('Administrar suscripción'));
        await tester.pumpAndSettle();
        expect(opened.single.host, 'play.google.com');
      });
    }

    testWidgets('an active plan: nothing', (tester) async {
      server.status = subscriptionStatus(plan: storePlan());
      await pumpBanner(tester);

      expect(find.text(_billing), findsNothing);
    });

    testWidgets('module OFF: nothing, and the status is never read', (
      tester,
    ) async {
      server.status = subscriptionStatus(
        plan: storePlan(state: SubscriptionState.gracePeriod),
      );
      await pumpBanner(tester, modules: {});

      expect(find.text(_billing), findsNothing);
      expect(server.statusCalls, 0);
    });
  });

  group('Registro subtitle (M7 Should)', () {
    const cobalto = {AppModule.redesignCobalto};

    testWidgets('ON: "Prueba gratis 7 días. Sin tarjeta."', (tester) async {
      await harness.pump(
        tester,
        location: AuthRoutes.register,
        alsoEnabled: {...cobalto, AppModule.subscriptions},
      );

      expect(find.text(_trialNote), findsOneWidget);
    });

    testWidgets('OFF: as before', (tester) async {
      await harness.pump(
        tester,
        location: AuthRoutes.register,
        alsoEnabled: cobalto,
      );

      expect(find.text(_trialNote), findsNothing);
    });
  });
}
