import 'dart:async';

import 'package:control_contable/api/generated/models/access_level.dart';
import 'package:control_contable/core/access/read_only_access.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/features/subscriptions/application/purchase_controller.dart';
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
  _reviewFixes();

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

  group('sync (M7-5.3)', () {
    testWidgets('after a sync: profile re-read, read-only forgotten', (
      tester,
    ) async {
      harness.server.statusAfterSync = subscriptionStatus();
      await harness.pump(tester);
      harness.app.container
          .read(readOnlyAccessProvider.notifier)
          .markReadOnly();
      final profileReads = harness.app.profile.calls.length;

      await _tap(tester, 'Suscribirme');

      expect(harness.app.container.read(readOnlyAccessProvider), isFalse);
      expect(harness.app.profile.calls.length, greaterThan(profileReads));
    });

    testWidgets('the server unreachable after a store charge: Reintentar '
        'reuses the same Idempotency-Key', (tester) async {
      harness.server
        ..syncErrors.addAll([const ApiUnreachable(), const ApiUnexpected()])
        ..statusAfterSync = subscriptionStatus();
      await harness.pump(tester);

      await _tap(tester, 'Suscribirme');
      expect(find.text(_syncFailed), findsOneWidget);
      expect(find.text('¡Listo! Tu plan está activo.'), findsNothing);

      await _tap(tester, 'Reintentar');
      expect(find.text(_syncFailed), findsOneWidget);
      await _tap(tester, 'Reintentar');

      expect(harness.server.syncKeys, hasLength(3));
      expect(harness.server.syncKeys.toSet(), hasLength(1));
      expect(find.text('¡Listo! Tu plan está activo.'), findsOneWidget);
      expect(harness.store.calls.where((c) => c.startsWith('purchase')), [
        'purchase:cc_pro_yearly',
      ]);
    });

    testWidgets('each attempt gets its own Idempotency-Key', (tester) async {
      await harness.pump(tester);

      await _tap(tester, 'Restaurar compras');
      // The result's snack bar sits over the actions until it times out.
      await tester.pumpAndSettle(const Duration(seconds: 5));
      await _tap(tester, 'Restaurar compras');

      expect(harness.server.syncKeys, hasLength(2));
      expect(harness.server.syncKeys.toSet(), hasLength(2));
    });

    testWidgets('a restore with no active plan says so and stays', (
      tester,
    ) async {
      await harness.pump(tester);

      await _tap(tester, 'Restaurar compras');

      expect(
        find.text(
          'No encontramos una suscripción activa para restaurar en esta '
          'cuenta de la tienda.',
        ),
        findsOneWidget,
      );
      expect(harness.location, SubscriptionsRoutes.plans);
    });

    testWidgets('a restored plan says so and closes', (tester) async {
      harness.server.statusAfterSync = subscriptionStatus();
      await harness.pump(tester);

      await _tap(tester, 'Restaurar compras');

      expect(find.text('Restauramos tu plan.'), findsOneWidget);
      expect(harness.location, isNot(SubscriptionsRoutes.plans));
    });

    testWidgets('a charge the server does not show yet stays pending', (
      tester,
    ) async {
      await harness.pump(tester);

      await _tap(tester, 'Suscribirme');

      expect(find.text(_pending), findsOneWidget);
      expect(harness.server.syncKeys, hasLength(1));
    });

    testWidgets('pending: each resume syncs with a fresh key until active', (
      tester,
    ) async {
      harness.store.purchaseOutcome = const PurchasePending();
      await harness.pump(tester);
      await _tap(tester, 'Suscribirme');

      await _resume(tester);
      expect(harness.server.syncKeys, hasLength(1));
      expect(find.text(_pending), findsOneWidget);

      harness.server.statusAfterSync = subscriptionStatus();
      await _resume(tester);

      expect(harness.server.syncKeys, hasLength(2));
      expect(harness.server.syncKeys.toSet(), hasLength(2));
      expect(find.text('¡Listo! Tu plan está activo.'), findsOneWidget);
    });

    testWidgets('signing out drops a pending purchase', (tester) async {
      harness.store.purchaseOutcome = const PurchasePending();
      await harness.pump(tester);
      await _tap(tester, 'Suscribirme');

      await harness.app.session.end();
      await tester.pumpAndSettle();
      await _resume(tester);

      expect(
        harness.app.container.read(purchaseControllerProvider).step,
        PurchaseStep.idle,
      );
      expect(harness.server.syncKeys, isEmpty);
    });

    testWidgets('not pending: a resume syncs nothing', (tester) async {
      await harness.pump(tester);

      await _resume(tester);

      expect(harness.server.syncKeys, isEmpty);
    });

    testWidgets('results are announced (VoiceOver gets no snack bar)', (
      tester,
    ) async {
      harness.store.purchaseOutcome = const PurchaseCancelled();
      await harness.pump(tester);
      tester.takeAnnouncements();

      await _tap(tester, 'Suscribirme');

      expect(
        tester.takeAnnouncements().map((a) => a.message),
        contains('Compra cancelada. No se hizo ningún cargo.'),
      );
    });
  });
}

void _reviewFixes() {
  late PlanesHarness harness;

  setUp(() => harness = PlanesHarness());

  bool enabled(WidgetTester tester, String label) {
    final button = tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );
    return button.onPressed != null;
  }

  group('review fixes (PR #332)', () {
    testWidgets('pending: no second purchase or restore can start', (
      tester,
    ) async {
      harness.store.purchaseOutcome = const PurchasePending();
      await harness.pump(tester);
      await _tap(tester, 'Suscribirme');

      expect(enabled(tester, 'Suscribirme'), isFalse);
      expect(enabled(tester, 'Restaurar compras'), isFalse);
    });

    testWidgets('sync failed: only Reintentar, with the charged key', (
      tester,
    ) async {
      harness.server
        ..syncErrors.add(const ApiUnreachable())
        ..statusAfterSync = subscriptionStatus();
      await harness.pump(tester);
      await _tap(tester, 'Suscribirme');

      expect(enabled(tester, 'Suscribirme'), isFalse);
      expect(enabled(tester, 'Restaurar compras'), isFalse);
      final controller = harness.app.container.read(
        purchaseControllerProvider.notifier,
      );
      await controller.restore();
      await tester.pumpAndSettle();
      expect(harness.store.calls.where((c) => c == 'restore'), isEmpty);

      await _tap(tester, 'Reintentar');
      expect(harness.server.syncKeys.toSet(), hasLength(1));
      expect(find.text('¡Listo! Tu plan está activo.'), findsOneWidget);
    });

    testWidgets('a sync that throws anything ends in the failed state', (
      tester,
    ) async {
      harness.server.syncErrors.add(const FormatException('bad body'));
      await harness.pump(tester);

      await _tap(tester, 'Suscribirme');

      expect(find.text(_syncFailed), findsOneWidget);
    });

    testWidgets('signing out mid-purchase drops its result: no sync', (
      tester,
    ) async {
      harness.store.gate = Completer<void>();
      await harness.pump(tester);
      await tester.ensureVisible(find.text('Suscribirme'));
      await tester.tap(find.text('Suscribirme'));
      await tester.pump();

      await harness.app.session.end();
      harness.store.gate!.complete();
      await tester.pumpAndSettle();

      expect(harness.server.syncKeys, isEmpty);
      expect(harness.pending.saved, isNull);
    });

    testWidgets('legal documents failing: no purchase until the links load', (
      tester,
    ) async {
      harness.app.repository.documentsError = const ApiUnreachable();
      await harness.pump(tester);

      expect(find.text(_legalFailed), findsOneWidget);
      expect(enabled(tester, 'Suscribirme'), isFalse);
      expect(find.textContaining('Se cobra'), findsOneWidget);

      harness.app.repository.documentsError = null;
      await _tap(tester, 'Reintentar');

      expect(find.text('Términos y condiciones'), findsOneWidget);
      expect(enabled(tester, 'Suscribirme'), isTrue);
    });

    testWidgets('a store plan: Administrar instead of Suscribirme', (
      tester,
    ) async {
      harness.app.profile.access = proAccess;
      harness.server.status = subscriptionStatus(
        plan: storePlan(
          managementUrl: 'https://play.google.com/store/account/subscriptions',
        ),
      );
      await harness.pump(tester);

      expect(find.text('Suscribirme'), findsNothing);
      await _tap(tester, 'Administrar suscripción');
      expect(harness.app.opened.single.host, 'play.google.com');
    });

    testWidgets('granted access (comp): nothing to buy', (tester) async {
      harness.app.profile.access = proAccess.copyWith(access: AccessLevel.comp);
      await harness.pump(tester);

      expect(find.text('Suscribirme'), findsNothing);
      expect(find.text('Administrar suscripción'), findsNothing);
    });

    testWidgets('a charge whose sync failed survives an app kill: reopening '
        'Planes retries it with the same key', (tester) async {
      harness.server.syncErrors.add(const ApiUnreachable());
      await harness.pump(tester);
      await _tap(tester, 'Suscribirme');
      final key = harness.server.syncKeys.single;
      expect(harness.pending.saved?.syncKey, key);

      // A new process: a fresh app, the same device store.
      final next = PlanesHarness()
        ..pending.saved = harness.pending.saved
        ..server.statusAfterSync = subscriptionStatus();
      await next.pump(tester);

      expect(next.server.syncKeys, [key]);
      expect(next.pending.saved, isNull);
    });

    testWidgets('a pending purchase survives an app kill too', (tester) async {
      harness.store.purchaseOutcome = const PurchasePending();
      await harness.pump(tester);
      await _tap(tester, 'Suscribirme');
      expect(harness.pending.saved?.syncKey, isNull);
      expect(harness.pending.saved?.userId, harness.app.profile.user.id);

      final next = PlanesHarness()..pending.saved = harness.pending.saved;
      await next.pump(tester);

      expect(next.server.syncKeys, hasLength(1));
      expect(find.text(_pending), findsOneWidget);
    });

    testWidgets("another user's kept purchase is ignored", (tester) async {
      harness.pending.saved = (userId: 'someone-else', syncKey: 'k');
      await harness.pump(tester);

      expect(harness.server.syncKeys, isEmpty);
      expect(enabled(tester, 'Suscribirme'), isTrue);
    });
  });
}

const String _legalFailed =
    'No pudimos cargar los términos y el aviso de privacidad. Reintenta '
    'para poder suscribirte.';

const String _syncFailed =
    'La tienda confirmó tu compra, pero no pudimos activarla todavía. '
    'Reintenta en un momento.';

const String _pending =
    'Tu compra está pendiente de aprobación en la tienda. Cuando la '
    'confirme, activaremos tu plan.';

Future<void> _resume(WidgetTester tester) async {
  tester.binding
    ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
    ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
}
