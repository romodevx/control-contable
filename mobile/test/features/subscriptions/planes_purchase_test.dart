import 'dart:async';

import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/features/subscriptions/subscriptions_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pump_planes.dart';
import 'subscriptions_fakes.dart';

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

void main() {
  late PlanesHarness harness;

  setUp(() => harness = PlanesHarness());

  group('Suscribirme (M7-5.2 / M7-5.3)', () {
    testWidgets('buys the selected plan in the store sheet, syncs, closes', (
      tester,
    ) async {
      harness.server.statusAfterSync = subscriptionStatus();
      await harness.pump(tester);

      await _tap(tester, 'Suscribirme');

      expect(harness.store.calls, contains('purchase:cc_pro_yearly'));
      expect(harness.server.syncKeys, hasLength(1));
      expect(find.text('¡Listo! Tu plan está activo.'), findsOneWidget);
      expect(harness.location, isNot(SubscriptionsRoutes.plans));
    });

    testWidgets('busy while the store sheet is open: no second purchase', (
      tester,
    ) async {
      harness.store.gate = Completer<void>();
      await harness.pump(tester);

      await tester.ensureVisible(find.text('Suscribirme'));
      await tester.tap(find.text('Suscribirme'));
      await tester.pump();

      expect(find.bySemanticsLabel('Procesando'), findsOneWidget);
      expect(
        tester.widget<TextButton>(find.byType(TextButton).last).onPressed,
        isNull,
      );
      harness.store.gate!.complete();
      await tester.pumpAndSettle();
      expect(
        harness.store.calls.where((call) => call.startsWith('purchase')),
        hasLength(1),
      );
    });

    testWidgets('cancelled: told nothing was charged, no sync', (tester) async {
      harness.store.purchaseOutcome = const PurchaseCancelled();
      await harness.pump(tester);

      await _tap(tester, 'Suscribirme');

      expect(
        find.text('Compra cancelada. No se hizo ningún cargo.'),
        findsOneWidget,
      );
      expect(harness.server.syncKeys, isEmpty);
      expect(harness.location, SubscriptionsRoutes.plans);
    });

    testWidgets('pending: a persistent notice, no sync yet', (tester) async {
      harness.store.purchaseOutcome = const PurchasePending();
      await harness.pump(tester);

      await _tap(tester, 'Suscribirme');

      expect(
        find.text(
          'Tu compra está pendiente de aprobación en la tienda. Cuando la '
          'confirme, activaremos tu plan.',
        ),
        findsOneWidget,
      );
      expect(harness.server.syncKeys, isEmpty);
    });

    final failures = {
      PurchaseFailure.network:
          'No pudimos conectar con la tienda. Revisa tu internet e intenta '
          'de nuevo.',
      PurchaseFailure.notAllowed:
          'Las compras están desactivadas en este dispositivo.',
      PurchaseFailure.storeUnavailable:
          'Las compras no están disponibles en esta versión de la app.',
      PurchaseFailure.unknown:
          'La tienda no pudo completar la operación. Intenta de nuevo.',
    };
    for (final MapEntry(key: reason, value: message) in failures.entries) {
      testWidgets('store failure ${reason.name}: says so', (tester) async {
        harness.store.purchaseOutcome = PurchaseFailed(reason);
        await harness.pump(tester);

        await _tap(tester, 'Suscribirme');

        expect(find.text(message), findsOneWidget);
        expect(harness.server.syncKeys, isEmpty);
      });
    }
  });

  group('Restaurar compras', () {
    testWidgets('restores in the store, then syncs', (tester) async {
      harness.server.statusAfterSync = subscriptionStatus();
      await harness.pump(tester);

      await _tap(tester, 'Restaurar compras');

      expect(harness.store.calls, contains('restore'));
      expect(harness.server.syncKeys, hasLength(1));
    });

    testWidgets('works with an empty offering too', (tester) async {
      harness
        ..store.offering = null
        ..server.statusAfterSync = subscriptionStatus();
      await harness.pump(tester);

      await _tap(tester, 'Restaurar compras');

      expect(harness.store.calls, contains('restore'));
    });
  });

  testWidgets('a sync the server refuses is a failure, never access', (
    tester,
  ) async {
    harness.server.syncErrors.add(const ApiUnexpected());
    await harness.pump(tester);

    await _tap(tester, 'Suscribirme');

    expect(find.text('¡Listo! Tu plan está activo.'), findsNothing);
  });
}
