import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/router/app_router.dart';
import 'package:control_contable/core/widgets/cobalto/bottom_nav.dart';
import 'package:control_contable/features/annual/presentation/annual_entry_button.dart';
import 'package:control_contable/features/auth/presentation/account_button.dart';
import 'package:control_contable/features/auth/presentation/sign_out_button.dart';
import 'package:control_contable/features/dashboard/data/dashboard_repository.dart';
import 'package:control_contable/features/expenses/expenses_routes.dart';
import 'package:control_contable/features/expenses/presentation/expenses_screen.dart';
import 'package:control_contable/features/history/presentation/history_entry_button.dart';
import 'package:control_contable/features/home/presentation/home_screen.dart';
import 'package:control_contable/features/incomes/incomes_routes.dart';
import 'package:control_contable/features/incomes/presentation/incomes_screen.dart';
import 'package:control_contable/features/reminders/presentation/reminders_entry_button.dart';
import 'package:control_contable/features/tax_engine/presentation/estimate_screen.dart';
import 'package:control_contable/features/tax_engine/tax_engine_routes.dart';
import 'package:control_contable/features/taxpayers/data/active_taxpayer_store.dart';
import 'package:control_contable/features/taxpayers/data/taxpayers_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/flag_variants.dart';
import '../auth/pump_auth.dart';
import '../dashboard/pump_dashboard.dart' show FakeDashboardRepository;
import '../reminders/pump_reminders.dart';
import '../taxpayers/taxpayers_fakes.dart';
import 'pump_shell.dart';

const String _reminderLink = 'controlcontable://estimate?period=2026-04';

/// RD-2.3: every location outside the shell answers the same with the
/// redesign ON and OFF, so links (reminder pushes, `/estimado`) keep working.
void main() {
  testWidgetsFlagOnOff(
    'a reminder push opens the estimate of its period',
    AppModule.redesignCobalto,
    (tester, variant) async {
      final harness = RemindersHarness();
      await harness.pump(tester, modules: variant.enabled, location: null);

      harness.messaging.tap(_reminderLink);
      await tester.pumpAndSettle();

      expect(harness.location, TaxEngineRoutes.estimateOf('2026-04'));
      expect(find.byType(EstimateScreen), findsOneWidget);
    },
    base: remindersModules,
  );

  testWidgetsFlagOnOff(
    'the notification that launched the app is followed',
    AppModule.redesignCobalto,
    (tester, variant) async {
      final harness = RemindersHarness();
      harness.messaging.launchLink = _reminderLink;
      await harness.pump(tester, modules: variant.enabled, location: null);

      expect(harness.location, TaxEngineRoutes.estimateOf('2026-04'));
      expect(find.byType(EstimateScreen), findsOneWidget);
    },
    base: remindersModules,
  );

  testWidgetsFlagOnOff(
    '/estimado opens the estimate',
    AppModule.redesignCobalto,
    (tester, variant) async {
      final harness = RemindersHarness();
      await harness.pump(tester, modules: variant.enabled, location: null);

      harness.container
          .read(appRouterProvider)
          .go(TaxEngineRoutes.estimateOf('2026-04'));
      await tester.pumpAndSettle();

      expect(find.byType(EstimateScreen), findsOneWidget);
    },
    base: remindersModules,
  );

  final listLinks = <String, Type>{
    IncomesRoutes.listOf('2026-09'): IncomesScreen,
    ExpensesRoutes.listOf('2026-09'): ExpensesScreen,
  };
  for (final MapEntry(key: link, value: screen) in listLinks.entries) {
    testWidgetsFlagOnOff(
      '$link opens $screen on its month',
      AppModule.redesignCobalto,
      (tester, variant) async {
        final harness = ShellHarness();
        await harness.pump(tester, modules: variant.enabled, location: link);

        expect(harness.location, link);
        expect(find.byType(screen), findsOneWidget);
      },
      base: shellModules,
    );
  }

  testWidgetsFlagOnOff(
    'a link that waited on the splash lands where it was going',
    AppModule.redesignCobalto,
    (tester, variant) async {
      final harness = ShellHarness();
      await harness.pump(
        tester,
        modules: variant.enabled,
        signedIn: true,
        location: IncomesRoutes.list,
      );

      expect(harness.location, IncomesRoutes.list);
      expect(find.byType(IncomesScreen), findsOneWidget);
    },
    base: {...shellModules, AppModule.auth},
  );

  group('flag OFF regression: Home keeps its app bar', () {
    const barModules = {
      AppModule.taxpayers,
      AppModule.taxEngine,
      AppModule.dashboard,
      AppModule.annual,
      AppModule.history,
      AppModule.reminders,
    };

    testWidgets('every old action is still in the bar, and no bottom nav', (
      tester,
    ) async {
      final taxpayers = FakeTaxpayersRepository();
      taxpayers.taxpayers.add(taxpayer());
      await AuthHarness().pump(
        tester,
        signedIn: true,
        alsoEnabled: barModules,
        overrides: [
          taxpayersRepositoryProvider.overrideWithValue(taxpayers),
          dashboardRepositoryProvider.overrideWithValue(
            FakeDashboardRepository(),
          ),
          activeTaxpayerStoreProvider.overrideWithValue(
            InMemoryActiveTaxpayerStore(),
          ),
        ],
      );

      final bar = find.descendant(
        of: find.byType(HomeScreen),
        matching: find.byType(AppBar),
      );
      for (final action in [
        AnnualEntryButton,
        HistoryEntryButton,
        RemindersEntryButton,
        AccountButton,
        SignOutButton,
      ]) {
        expect(
          find.descendant(of: bar, matching: find.byType(action)),
          findsOneWidget,
          reason: '$action',
        );
      }
      expect(find.byType(CobaltoBottomNav), findsNothing);
    });
  });
}
