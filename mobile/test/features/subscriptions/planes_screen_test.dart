import 'dart:async';

import 'package:control_contable/api/generated/models/access_level.dart';
import 'package:control_contable/api/generated/models/access_summary.dart';
import 'package:control_contable/core/purchases/fake_purchases_gateway.dart';
import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/core/router/app_router.dart';
import 'package:control_contable/features/subscriptions/subscriptions_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/cobalto_a11y.dart';
import 'pump_planes.dart';
import 'subscriptions_fakes.dart';

const PlanOffer _weekly = PlanOffer(
  id: r'$rc_weekly',
  productId: 'cc_pro_weekly',
  period: PlanPeriod.weekly,
  priceString: r'$89.00',
  priceMicros: 89000000,
  currencyCode: 'MXN',
);

Finder _plan(String productId) => find.byKey(ValueKey('plan-$productId'));

const String _androidYearly =
    r'Se cobra $2,990.00 a tu cuenta de Google Play. La suscripción se '
    r'renueva automáticamente cada año por $2,990.00 hasta que la canceles. '
    'Puedes cancelarla en cualquier momento en Google Play > Pagos y '
    'suscripciones; conservas el acceso hasta el fin del periodo pagado.';

void main() {
  late PlanesHarness harness;

  setUp(() => harness = PlanesHarness());

  group('Planes (M7-5.2), module_subscriptions ON', () {
    testWidgets('the offering: yearly preselected, savings from store prices', (
      tester,
    ) async {
      tallView(tester);
      await harness.pump(tester);

      expect(find.text('Tus impuestos claros, todo el año'), findsOneWidget);
      expect(find.text('Mensual'), findsOneWidget);
      expect(find.text('Anual'), findsOneWidget);
      expect(find.text(r'$299.00'), findsOneWidget);
      expect(find.text(r'$2,990.00'), findsOneWidget);
      expect(find.text('MXN al mes'), findsOneWidget);
      expect(find.text('MXN al año'), findsOneWidget);
      expect(find.text('Cancela cuando quieras'), findsOneWidget);
      expect(find.text(r'Equivale a $249.17 al mes'), findsOneWidget);
      expect(find.text('Ahorra 16\u00A0%'), findsOneWidget);
      expect(find.textContaining('gratis'), findsNothing);
      expect(
        tester.getSemantics(_plan('cc_pro_yearly')),
        isSemantics(isChecked: true, isInMutuallyExclusiveGroup: true),
      );
      expect(
        tester.getSemantics(_plan('cc_pro_monthly')),
        isSemantics(isChecked: false),
      );
      expect(find.text(_androidYearly), findsOneWidget);
    });

    testWidgets('three packages, shortest first, each with its savings', (
      tester,
    ) async {
      tallView(tester);
      harness.store.offering = PlanOffering([
        ...FakePurchasesGateway.sampleOffering.packages.reversed,
        _weekly,
      ]);
      await harness.pump(tester);

      final tops = [
        for (final id in ['cc_pro_weekly', 'cc_pro_monthly', 'cc_pro_yearly'])
          tester.getTopLeft(_plan(id)).dy,
      ];
      expect(tops, orderedEquals([...tops]..sort()));
      expect(find.text('Semanal'), findsOneWidget);
      expect(find.text('MXN a la semana'), findsOneWidget);
      expect(find.text('Ahorra 22\u00A0%'), findsOneWidget);
      expect(find.text('Ahorra 35\u00A0%'), findsOneWidget);
    });

    testWidgets('picking a plan selects it; the legal copy follows its price', (
      tester,
    ) async {
      tallView(tester);
      await harness.pump(tester);

      await tester.ensureVisible(_plan('cc_pro_monthly'));
      await tester.tap(_plan('cc_pro_monthly'));
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(_plan('cc_pro_monthly')),
        isSemantics(isChecked: true),
      );
      expect(
        find.textContaining(
          r'Se cobra $299.00 a tu cuenta de Google Play. La suscripción se '
          r'renueva automáticamente cada mes por $299.00',
        ),
        findsOneWidget,
      );
    });

    testWidgets('on iOS the App Store terms', (tester) async {
      tallView(tester);
      harness.platform = StorePlatform.appStore;
      await harness.pump(tester);

      expect(
        find.text(
          r'Se cobra $2,990.00 a tu cuenta de Apple al confirmar la compra. '
          r'La suscripción se renueva automáticamente cada año por $2,990.00, '
          'salvo que la canceles al menos 24 horas antes de que termine el '
          'periodo actual. Adminístrala o cancélala en Ajustes > Apple ID > '
          'Suscripciones.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('Términos and Aviso de privacidad open the current documents', (
      tester,
    ) async {
      tallView(tester);
      await harness.pump(tester);

      await tester.ensureVisible(find.text('Términos y condiciones'));
      await tester.tap(find.text('Términos y condiciones'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Aviso de privacidad'));
      await tester.tap(find.text('Aviso de privacidad'));
      await tester.pumpAndSettle();

      expect(harness.app.opened.map((uri) => uri.path), [
        '/legal/terminos',
        '/legal/aviso-integral',
      ]);
    });

    testWidgets('the trial chip and intro come from the server access', (
      tester,
    ) async {
      tallView(tester);
      await harness.pump(tester);

      expect(find.text('Prueba gratuita: quedan 7 días'), findsOneWidget);
      expect(
        find.text(
          'Al terminar la prueba puedes consultar tu información, pero '
          'registrar movimientos requiere un plan.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('read-only: "Tu prueba terminó"', (tester) async {
      tallView(tester);
      harness.app.profile.access = readOnlyAccess;
      await harness.pump(tester);

      expect(find.text('Tu prueba terminó'), findsOneWidget);
    });

    testWidgets('a store plan: "Suscripción activa"', (tester) async {
      tallView(tester);
      harness.app.profile.access = const AccessSummary(
        access: AccessLevel.pro,
        trialEndsAt: null,
        trialDaysLeft: null,
        incomesRemaining: null,
        expensesRemaining: null,
      );
      await harness.pump(tester);

      expect(find.text('Suscripción activa'), findsOneWidget);
    });

    testWidgets('loading: a labeled progress until the store answers', (
      tester,
    ) async {
      tallView(tester);
      harness.store.offeringGate = Completer<void>();
      await harness.pump(tester, settle: false);

      expect(find.bySemanticsLabel('Cargando planes'), findsOneWidget);
      expect(find.text('Suscribirme'), findsNothing);

      harness.store.offeringGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Anual'), findsOneWidget);
    });

    testWidgets('offline: says so, and Reintentar reads the store again', (
      tester,
    ) async {
      tallView(tester);
      harness.store.offeringError = const PurchasesException(
        PurchaseFailure.network,
      );
      await harness.pump(tester);

      expect(
        find.text('Sin conexión. Revisa tu internet e intenta de nuevo.'),
        findsOneWidget,
      );
      expect(find.text('Suscribirme'), findsNothing);

      harness.store.offeringError = null;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();

      expect(find.text('Anual'), findsOneWidget);
    });

    testWidgets('another store failure: the generic message', (tester) async {
      tallView(tester);
      harness.store.offeringError = const PurchasesException(
        PurchaseFailure.unknown,
      );
      await harness.pump(tester);

      expect(
        find.text('No pudimos cargar los planes de la tienda.'),
        findsOneWidget,
      );
    });

    testWidgets('an empty offering: no plans, Restaurar and links remain', (
      tester,
    ) async {
      tallView(tester);
      harness.store.offering = null;
      await harness.pump(tester);

      expect(
        find.text(
          'Por ahora la tienda no tiene planes disponibles. Intenta más '
          'tarde.',
        ),
        findsOneWidget,
      );
      expect(find.text('Suscribirme'), findsNothing);
      expect(find.text('Restaurar compras'), findsOneWidget);
      expect(find.text('Términos y condiciones'), findsOneWidget);
    });

    testWidgets('the store is configured with the user id, never anonymous', (
      tester,
    ) async {
      await harness.pump(tester);

      expect(
        harness.store.calls.first,
        'configure:${harness.app.profile.user.id}',
      );
    });

    testWidgets('Cerrar returns to where the user was', (tester) async {
      await harness.pump(tester);

      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();

      expect(harness.location, isNot(SubscriptionsRoutes.plans));
    });
  });

  group('module_subscriptions OFF', () {
    testWidgets('/planes is not found', (tester) async {
      await harness.pump(tester, modules: {});

      expect(harness.location, AppRoutes.notFound);
      expect(find.text('Suscribirme'), findsNothing);
    });
  });

  group('a11y (RD-11.1)', () {
    cobaltoA11ySweep(
      'Planes',
      (tester, brightness) => harness.pump(tester, brightness: brightness),
    );
    cobaltoA11ySweep('Planes, empty offering', (tester, brightness) {
      harness.store.offering = null;
      return harness.pump(tester, brightness: brightness);
    });
  });
}
