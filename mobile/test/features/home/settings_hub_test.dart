import 'package:control_contable/api/generated/models/access_level.dart';
import 'package:control_contable/api/generated/models/access_summary.dart';
import 'package:control_contable/api/generated/models/subscription_store.dart';
import 'package:control_contable/core/access/read_only_access.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/core/purchases/purchases_gateway.dart';
import 'package:control_contable/core/session/session.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:control_contable/features/auth/auth_routes.dart';
import 'package:control_contable/features/home/home_routes.dart';
import 'package:control_contable/features/reminders/reminders_routes.dart';
import 'package:control_contable/features/subscriptions/data/subscriptions_repository.dart';
import 'package:control_contable/features/subscriptions/subscriptions_routes.dart';
import 'package:control_contable/features/taxpayers/data/active_taxpayer_store.dart';
import 'package:control_contable/features/taxpayers/data/taxpayers_repository.dart';
import 'package:control_contable/features/taxpayers/taxpayers_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../ai_assist/fake_ai_assist_repository.dart';
import '../auth/pump_auth.dart';
import '../subscriptions/subscriptions_fakes.dart';
import '../taxpayers/taxpayers_fakes.dart';
import 'pump_shell.dart' show SequenceFlagsRepository;

const String _secondId = '0192f0c4-7b1e-7c3a-9d2e-6f1a2b3c4d99';

/// Every module the hub reads, with the redesign on.
const Set<AppModule> _hubModules = {
  AppModule.redesignCobalto,
  AppModule.taxpayers,
  AppModule.reminders,
  AppModule.aiAssist,
};

void main() {
  late AuthHarness harness;
  late FakeTaxpayersRepository taxpayers;
  late FakeSubscriptionsRepository subscriptions;

  setUp(() {
    harness = AuthHarness();
    subscriptions = FakeSubscriptionsRepository();
    taxpayers = FakeTaxpayersRepository()
      ..taxpayers.addAll([
        taxpayer(regimes: [heldRegime('612', name: 'Actividades')]),
        taxpayer(id: _secondId, displayName: 'Estudio Lumen'),
      ]);
  });

  Future<void> pumpHub(
    WidgetTester tester, {
    Set<AppModule> modules = _hubModules,
    Brightness brightness = Brightness.light,
  }) => harness.pump(
    tester,
    signedIn: true,
    alsoEnabled: modules,
    brightness: brightness,
    location: CobaltoTabRoutes.settings,
    overrides: [
      taxpayersRepositoryProvider.overrideWithValue(taxpayers),
      activeTaxpayerStoreProvider.overrideWithValue(
        InMemoryActiveTaxpayerStore(),
      ),
      aiAssistRepositoryProvider.overrideWithValue(FakeAiAssistRepository()),
      subscriptionsRepositoryProvider.overrideWithValue(subscriptions),
      storePlatformProvider.overrideWithValue(StorePlatform.playStore),
    ],
  );

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  group('Ajustes hub (RD-9.1), flag ON', () {
    testWidgets('the account, taxpayers, account facts and sign-out', (
      tester,
    ) async {
      await pumpHub(tester);

      expect(find.text('Ajustes'), findsWidgets);
      expect(find.text('Ana Gómez'), findsOneWidget);
      expect(find.text('ana@example.mx'), findsOneWidget);
      expect(find.text('AG'), findsOneWidget);
      expect(find.text('Contribuyentes'), findsOneWidget);
      expect(find.text('612 · Actividades'), findsOneWidget);
      expect(find.text('Activo'), findsOneWidget);
      expect(find.text('Estudio Lumen'), findsOneWidget);
      expect(find.text('Sin régimen vigente'), findsOneWidget);
      expect(find.text('Registrar contribuyente'), findsOneWidget);
      expect(find.text('Cuenta'), findsOneWidget);
      expect(find.text('Prueba gratuita · quedan 7 días'), findsOneWidget);
      expect(find.text('Usaste 0 de 10 escaneos'), findsOneWidget);
      expect(find.text('Aviso de privacidad'), findsOneWidget);
      expect(find.text('Cerrar sesión'), findsOneWidget);
    });

    testWidgets('plans are M7: no "Ver planes", no AI switch, no giro', (
      tester,
    ) async {
      await pumpHub(tester);

      expect(find.text('Ver planes'), findsNothing);
      expect(find.text('Actividad'), findsNothing);
      expect(find.byType(Switch), findsNothing);
    });

    testWidgets('a write refused as read-only shows the plan as read-only', (
      tester,
    ) async {
      await pumpHub(tester);
      harness.container.read(readOnlyAccessProvider.notifier).markReadOnly();
      await tester.pumpAndSettle();

      expect(find.text('Solo consulta: tu prueba terminó'), findsOneWidget);
    });

    testWidgets('a store plan reads "Suscripción activa"', (tester) async {
      harness.profile.access = const AccessSummary(
        access: AccessLevel.pro,
        trialEndsAt: null,
        trialDaysLeft: null,
        incomesRemaining: null,
        expensesRemaining: null,
      );
      await pumpHub(tester);

      expect(find.text('Suscripción activa'), findsOneWidget);
    });

    testWidgets('Cerrar sesión signs out from the hub', (tester) async {
      await pumpHub(tester);

      await tapText(tester, 'Cerrar sesión');

      expect(harness.session.status, SessionStatus.signedOut);
      expect(harness.repository.loggedOut, isNotEmpty);
      // RD-10: with the redesign ON the login screen is the Cobalto one.
      expect(find.text('Entra a tu cuenta'), findsOneWidget);
    });

    final rows = {
      'Ana Gómez': AuthRoutes.profile,
      'Estudio Lumen': TaxpayersRoutes.settings(_secondId),
      'Registrar contribuyente': TaxpayersRoutes.onboarding,
      'Recordatorios': RemindersRoutes.settings,
    };
    for (final MapEntry(key: row, value: location) in rows.entries) {
      testWidgets('"$row" opens $location over the shell', (tester) async {
        await pumpHub(tester);

        await tapText(tester, row);

        expect(harness.router.state.uri.toString(), location);
      });
    }

    testWidgets('the privacy row opens the current privacy notice', (
      tester,
    ) async {
      await pumpHub(tester);

      await tapText(tester, 'Aviso de privacidad');

      expect(harness.opened.single.path, contains('aviso'));
    });

    testWidgets('each row shows only while its module is on', (tester) async {
      await pumpHub(tester, modules: {AppModule.redesignCobalto});

      expect(find.text('Ana Gómez'), findsOneWidget);
      expect(find.text('Contribuyentes'), findsNothing);
      expect(find.text('Recordatorios'), findsNothing);
      expect(find.text('Asistente con IA'), findsNothing);
      expect(find.text('Cerrar sesión'), findsOneWidget);
    });

    for (final brightness in Brightness.values) {
      testWidgets('meets the tap-target, label and contrast guidelines '
          '(${brightness.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpHub(tester, brightness: brightness);

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }

    testWidgets('back from Mi cuenta after the hub went away (the flag '
        'turned off meanwhile) does not touch the gone card', (tester) async {
      final on = {AppModule.auth, ..._hubModules};
      final off = {...on}..remove(AppModule.redesignCobalto);
      await harness.pump(
        tester,
        signedIn: true,
        location: CobaltoTabRoutes.settings,
        flagsRepository: SequenceFlagsRepository([on, off]),
        overrides: [
          taxpayersRepositoryProvider.overrideWithValue(taxpayers),
          activeTaxpayerStoreProvider.overrideWithValue(
            InMemoryActiveTaxpayerStore(),
          ),
          aiAssistRepositoryProvider.overrideWithValue(
            FakeAiAssistRepository(),
          ),
        ],
      );
      await tapText(tester, 'Ana Gómez');
      expect(harness.router.state.uri.toString(), AuthRoutes.profile);

      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Ana Gómez'), findsNothing, reason: 'hub is gone');

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('the account card is one named control', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpHub(tester);

      expect(
        find.bySemanticsLabel('Mi cuenta: Ana Gómez, ana@example.mx'),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('flag OFF', () {
    testWidgets('Home keeps the app-bar account and sign-out icons; no hub', (
      tester,
    ) async {
      await harness.pump(
        tester,
        signedIn: true,
        alsoEnabled: {AppModule.taxpayers},
        overrides: [
          taxpayersRepositoryProvider.overrideWithValue(taxpayers),
          activeTaxpayerStoreProvider.overrideWithValue(
            InMemoryActiveTaxpayerStore(),
          ),
        ],
      );

      expect(find.byTooltip('Mi cuenta'), findsOneWidget);
      expect(find.byTooltip('Cerrar sesión'), findsOneWidget);
      expect(find.text('Aviso de privacidad'), findsNothing);
    });
  });

  group('plan rows (M7-5.4)', () {
    const plansOn = {..._hubModules, AppModule.subscriptions};
    const manage = 'Administrar suscripción';

    testWidgets('OFF: the plan status stays read-only', (tester) async {
      await pumpHub(tester);

      await tapText(tester, 'Prueba gratuita · quedan 7 días');

      expect(harness.router.state.uri.toString(), CobaltoTabRoutes.settings);
      expect(find.text(manage), findsNothing);
      expect(subscriptions.statusCalls, 0);
    });

    testWidgets('ON, no store plan: the plan row opens Planes', (tester) async {
      await pumpHub(tester, modules: plansOn);

      await tapText(tester, 'Prueba gratuita · quedan 7 días');

      expect(harness.router.state.uri.toString(), SubscriptionsRoutes.plans);
      expect(find.text(manage), findsNothing);
    });

    testWidgets('ON, a store plan: Administrar opens its management_url', (
      tester,
    ) async {
      harness.profile.access = proAccess;
      subscriptions.status = subscriptionStatus(
        plan: storePlan(
          managementUrl:
              'https://play.google.com/store/account/subscriptions'
              '?sku=cc_pro_yearly&package=mx.example',
        ),
      );
      await pumpHub(tester, modules: plansOn);

      expect(
        find.text('Eliminar tu cuenta no cancela tu suscripción.'),
        findsOneWidget,
      );
      await tapText(tester, manage);

      expect(harness.opened.single.queryParameters['sku'], 'cc_pro_yearly');
      expect(harness.router.state.uri.toString(), CobaltoTabRoutes.settings);
    });

    testWidgets('ON, a management_url that is not https: the store page', (
      tester,
    ) async {
      harness.profile.access = proAccess;
      subscriptions.status = subscriptionStatus(
        plan: storePlan(
          store: SubscriptionStore.appStore,
          managementUrl: 'http://example.com/manage',
        ),
      );
      await pumpHub(tester, modules: plansOn);

      await tapText(tester, manage);

      expect(
        harness.opened.single,
        Uri.parse('https://apps.apple.com/account/subscriptions'),
      );
    });

    testWidgets('ON, the status cannot be read: the device store page', (
      tester,
    ) async {
      harness.profile.access = proAccess;
      subscriptions.statusError = const ApiUnreachable();
      await pumpHub(tester, modules: plansOn);

      await tapText(tester, manage);

      expect(
        harness.opened.single,
        Uri.parse('https://play.google.com/store/account/subscriptions'),
      );
    });

    testWidgets('ON, granted access (comp): read-only, nothing to manage', (
      tester,
    ) async {
      harness.profile.access = proAccess.copyWith(access: AccessLevel.comp);
      await pumpHub(tester, modules: plansOn);

      await tapText(tester, 'Acceso otorgado');

      expect(harness.router.state.uri.toString(), CobaltoTabRoutes.settings);
      expect(find.text(manage), findsNothing);
    });
  });
}
