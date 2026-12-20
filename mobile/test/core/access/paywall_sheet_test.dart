import 'dart:async';

import 'package:control_contable/core/access/paywall_sheet.dart';
import 'package:control_contable/core/access/plans_location.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_repository.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../helpers/fake_flags_repository.dart';

const String _plans = '/planes-de-prueba';

Future<void> _pumpSheet(
  WidgetTester tester, {
  required Set<AppModule> enabled,
  String? plansLocation = _plans,
}) async {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => unawaited(
                showPaywallSheet(context, title: 'Título', body: 'Cuerpo'),
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
      GoRoute(
        path: _plans,
        builder: (context, state) => const Scaffold(body: Text('PLANES')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        flagsRepositoryProvider.overrideWithValue(FakeFlagsRepository(enabled)),
        plansLocationProvider.overrideWithValue(plansLocation),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('es', 'MX'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('module_subscriptions OFF: the sheet is as before', (
    tester,
  ) async {
    await _pumpSheet(tester, enabled: {});

    expect(find.text('Título'), findsOneWidget);
    expect(find.text('Entendido'), findsOneWidget);
    expect(find.text('Ver planes'), findsNothing);
  });

  testWidgets('ON: "Ver planes" closes the sheet and opens Planes', (
    tester,
  ) async {
    await _pumpSheet(tester, enabled: {AppModule.subscriptions});

    await tester.tap(find.text('Ver planes'));
    await tester.pumpAndSettle();

    expect(find.text('Título'), findsNothing);
    expect(find.text('PLANES'), findsOneWidget);
  });

  testWidgets('ON but no Planes in this build: no "Ver planes"', (
    tester,
  ) async {
    await _pumpSheet(
      tester,
      enabled: {AppModule.subscriptions},
      plansLocation: null,
    );

    expect(find.text('Ver planes'), findsNothing);
  });
}
