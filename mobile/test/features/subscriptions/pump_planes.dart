import 'dart:async';

import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/purchases/fake_purchases_gateway.dart';
import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/core/purchases/purchases_gateway.dart';
import 'package:control_contable/features/subscriptions/data/pending_purchase_store.dart';
import 'package:control_contable/features/subscriptions/data/subscriptions_repository.dart';
import 'package:control_contable/features/subscriptions/subscriptions_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../auth/pump_auth.dart';
import 'subscriptions_fakes.dart';

/// The modules the Planes screen needs, with the redesign on.
const Set<AppModule> planesModules = {
  AppModule.subscriptions,
  AppModule.redesignCobalto,
};

/// What a Planes widget test scripts and observes: the app signed in, a
/// fake store and a fake subscriptions server.
class PlanesHarness {
  /// The app (session, profile, legal documents, opened links).
  final AuthHarness app = AuthHarness();

  /// The store.
  final FakePurchasesGateway store = FakePurchasesGateway();

  /// Our server's subscription endpoints.
  final FakeSubscriptionsRepository server = FakeSubscriptionsRepository();

  /// The device's store.
  StorePlatform platform = StorePlatform.playStore;

  /// What the device kept of an unsynced purchase.
  final InMemoryPendingPurchaseStore pending = InMemoryPendingPurchaseStore();

  /// Boots signed in with [modules] and pushes Planes over home.
  Future<void> pump(
    WidgetTester tester, {
    Set<AppModule> modules = planesModules,
    Brightness brightness = Brightness.light,
    List<Override> overrides = const [],
    bool open = true,
    bool settle = true,
  }) async {
    await app.pump(
      tester,
      signedIn: true,
      alsoEnabled: modules,
      brightness: brightness,
      overrides: [
        purchasesGatewayProvider.overrideWithValue(store),
        storePlatformProvider.overrideWithValue(platform),
        subscriptionsRepositoryProvider.overrideWithValue(server),
        pendingPurchaseStoreProvider.overrideWithValue(pending),
        ...overrides,
      ],
    );
    if (!open) return;
    unawaited(app.router.push<void>(SubscriptionsRoutes.plans));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump();
    }
  }

  /// The location on top.
  String get location => app.router.state.uri.toString();
}

/// Makes the test view a tall phone so the whole screen is laid out.
void tallView(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(390, 1600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}
