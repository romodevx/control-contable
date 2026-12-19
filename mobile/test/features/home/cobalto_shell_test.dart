import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/router/app_router.dart';
import 'package:control_contable/core/session/session.dart';
import 'package:control_contable/core/widgets/cobalto/bottom_nav.dart';
import 'package:control_contable/features/expenses/expenses_routes.dart';
import 'package:control_contable/features/expenses/presentation/expenses_screen.dart';
import 'package:control_contable/features/home/home_routes.dart';
import 'package:control_contable/features/home/presentation/cobalto/annual_tab.dart';
import 'package:control_contable/features/home/presentation/cobalto/capture_sheet.dart';
import 'package:control_contable/features/home/presentation/cobalto/movements_tab.dart';
import 'package:control_contable/features/home/presentation/cobalto/settings_tab.dart';
import 'package:control_contable/features/home/presentation/home_screen.dart';
import 'package:control_contable/features/incomes/incomes_routes.dart';
import 'package:control_contable/features/incomes/presentation/incomes_screen.dart';
import 'package:control_contable/features/movements/presentation/movement_list.dart';
import 'package:control_contable/features/movements/presentation/movements_screen.dart';
import 'package:control_contable/features/taxpayers/taxpayers_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/flag_variants.dart';
import '../taxpayers/taxpayers_fakes.dart';
import 'pump_shell.dart';

void main() {
  late ShellHarness harness;

  setUp(() => harness = ShellHarness());

  testWidgetsFlagOnOff(
    'Home sits in the Cobalto shell only with the redesign',
    AppModule.redesignCobalto,
    (tester, variant) async {
      await harness.pump(tester, modules: variant.enabled);

      expect(harness.location, AppRoutes.home);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(
        find.byType(CobaltoBottomNav),
        variant.isOn ? findsOneWidget : findsNothing,
      );
      if (variant.isOn) {
        expect(harness.selectedSlot(tester), CobaltoNavSlot.inicio);
      }
    },
    base: shellModules,
  );

  group('tabs (flag ON)', () {
    testWidgets('each tab opens its own location and selects its slot', (
      tester,
    ) async {
      await harness.pump(tester);

      final tabs = {
        'Movimientos': (CobaltoTabRoutes.movements, CobaltoNavSlot.movimientos),
        'Anual': (CobaltoTabRoutes.annual, CobaltoNavSlot.anual),
        'Ajustes': (CobaltoTabRoutes.settings, CobaltoNavSlot.ajustes),
        'Inicio': (AppRoutes.home, CobaltoNavSlot.inicio),
      };
      for (final MapEntry(key: label, value: (path, slot)) in tabs.entries) {
        await harness.tapSlot(tester, label);

        expect(harness.location, path, reason: label);
        expect(harness.selectedSlot(tester), slot, reason: label);
      }
      expect(find.byType(CobaltoBottomNav), findsOneWidget);
    });

    testWidgets('Movimientos hosts the tab-native movements list', (
      tester,
    ) async {
      await harness.pump(tester);
      await harness.tapSlot(tester, 'Movimientos');

      expect(find.byType(MovementsTab), findsOneWidget);
      expect(find.byType(MovementsScreen), findsOneWidget);
      expect(find.byType(IncomesScreen), findsNothing);
      expect(find.byType(ExpensesScreen), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
    });

    testWidgets('Movimientos lists only the movements whose module is on', (
      tester,
    ) async {
      await harness.pump(
        tester,
        modules: {...cobaltoModules}..remove(AppModule.incomes),
      );
      await harness.tapSlot(tester, 'Movimientos');

      final screen = tester.widget<MovementsScreen>(
        find.byType(MovementsScreen),
      );
      expect(screen.showIncomes, isFalse);
      expect(screen.showExpenses, isTrue);
      expect(find.text('Todos'), findsNothing);
    });

    testWidgets('a tab keeps its state while another one is open', (
      tester,
    ) async {
      await harness.pump(tester);
      await harness.tapSlot(tester, 'Movimientos');
      await tester.tap(find.text('Gastos'));
      await tester.pumpAndSettle();
      final view = find.descendant(
        of: find.byType(MovementsScreen),
        matching: find.byType(MovementList),
      );
      expect(tester.widget<MovementList>(view).filter, MovementFilter.expenses);

      await harness.tapSlot(tester, 'Ajustes');
      await harness.tapSlot(tester, 'Movimientos');

      expect(tester.widget<MovementList>(view).filter, MovementFilter.expenses);
    });

    testWidgets('Anual and Ajustes host their placeholders', (tester) async {
      await harness.pump(tester);

      await harness.tapSlot(tester, 'Anual');
      expect(find.byType(AnnualTab), findsOneWidget);

      await harness.tapSlot(tester, 'Ajustes');
      expect(find.byType(SettingsTab), findsOneWidget);
    });

    testWidgets("Ajustes opens the active taxpayer's settings over the shell", (
      tester,
    ) async {
      await harness.pump(tester);
      await harness.tapSlot(tester, 'Ajustes');

      await tester.tap(find.text('612 · Régimen 612'));
      await tester.pumpAndSettle();

      expect(harness.location, TaxpayersRoutes.settings(taxpayer().id));
      expect(find.byType(CobaltoBottomNav), findsNothing);
    });
  });

  group('Capturar (flag ON)', () {
    testWidgets('opens the action sheet without switching tab', (tester) async {
      await harness.pump(tester);
      await harness.tapSlot(tester, 'Movimientos');

      await harness.tapSlot(tester, 'Capturar');

      expect(find.byType(CaptureSheet), findsOneWidget);
      expect(harness.location, CobaltoTabRoutes.movements);
      expect(harness.selectedSlot(tester), CobaltoNavSlot.movimientos);
    });

    final targets = {
      'Gasto': ExpensesRoutes.create,
      'Ingreso': IncomesRoutes.create,
    };
    for (final MapEntry(key: option, value: location) in targets.entries) {
      testWidgets('"$option" opens its capture form, and back returns to '
          'the tab', (tester) async {
        await harness.pump(tester);
        await harness.tapSlot(tester, 'Movimientos');
        await harness.tapSlot(tester, 'Capturar');

        await tester.tap(find.text(option));
        await tester.pumpAndSettle();

        expect(harness.location, location);
        expect(find.byType(CaptureSheet), findsNothing);

        await harness.pressBack(tester);

        expect(harness.location, CobaltoTabRoutes.movements);
        expect(harness.selectedSlot(tester), CobaltoNavSlot.movimientos);
      });
    }
  });

  group('Android back (flag ON)', () {
    testWidgets('on another tab it goes to Inicio', (tester) async {
      await harness.pump(tester);
      await harness.tapSlot(tester, 'Anual');

      await harness.pressBack(tester);

      expect(harness.location, AppRoutes.home);
      expect(harness.selectedSlot(tester), CobaltoNavSlot.inicio);
    });

    testWidgets('on Inicio it leaves the app', (tester) async {
      final exits = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          exits.add(call.method);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await harness.pump(tester);

      await harness.pressBack(tester);

      expect(exits, contains('SystemNavigator.pop'));
    });
  });

  group('the redesign flag flips mid-session (resume refresh)', () {
    Future<void> flip(
      WidgetTester tester, {
      required bool from,
      required String at,
      bool signedIn = false,
    }) async {
      final base = {...shellModules, if (signedIn) AppModule.auth};
      Set<AppModule> withFlag({required bool on}) => {
        ...base,
        if (on) AppModule.redesignCobalto,
      };
      await harness.pump(
        tester,
        flags: SequenceFlagsRepository([
          withFlag(on: from),
          withFlag(on: !from),
        ]),
        signedIn: signedIn,
      );
      harness.router.go(at);
      await tester.pumpAndSettle();

      await harness.resume(tester);
    }

    testWidgets('ON → OFF on a pushed screen keeps the screen', (tester) async {
      await flip(tester, from: true, at: IncomesRoutes.list);

      expect(tester.takeException(), isNull);
      expect(harness.location, IncomesRoutes.list);
      expect(find.byType(IncomesScreen), findsOneWidget);
      expect(find.byType(CobaltoBottomNav), findsNothing);
    });

    testWidgets('ON → OFF on a shell-only tab lands on Home', (tester) async {
      await flip(tester, from: true, at: CobaltoTabRoutes.movements);

      expect(tester.takeException(), isNull);
      expect(harness.location, AppRoutes.home);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(CobaltoBottomNav), findsNothing);
    });

    testWidgets('OFF → ON on Home brings the shell up', (tester) async {
      await flip(tester, from: false, at: AppRoutes.home);

      expect(tester.takeException(), isNull);
      expect(harness.location, AppRoutes.home);
      expect(find.byType(CobaltoBottomNav), findsOneWidget);
    });

    testWidgets('OFF → ON on a module screen keeps the screen', (tester) async {
      await flip(tester, from: false, at: ExpensesRoutes.list);

      expect(harness.location, ExpensesRoutes.list);
      expect(find.byType(ExpensesScreen), findsOneWidget);
    });

    for (final from in [true, false]) {
      testWidgets('${from ? 'ON → OFF' : 'OFF → ON'} reopens a module screen '
          'over Home, so back returns to Home', (tester) async {
        await flip(tester, from: from, at: IncomesRoutes.list);

        expect(harness.location, IncomesRoutes.list);
        expect(harness.router.canPop(), isTrue);

        await harness.pressBack(tester);

        expect(harness.location, AppRoutes.home);
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(
          find.byType(CobaltoBottomNav),
          from ? findsNothing : findsOneWidget,
        );
      });
    }

    for (final from in [true, false]) {
      testWidgets('${from ? 'ON → OFF' : 'OFF → ON'} on a location the new '
          'router does not know lands on Home', (tester) async {
        await flip(tester, from: from, at: '/no-existe');

        expect(tester.takeException(), isNull);
        expect(harness.location, AppRoutes.home);
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(
          find.byType(CobaltoBottomNav),
          from ? findsNothing : findsOneWidget,
        );
      });
    }

    for (final from in [true, false]) {
      testWidgets('signed in, ${from ? 'ON → OFF' : 'OFF → ON'} keeps the '
          'session', (tester) async {
        await flip(tester, from: from, at: IncomesRoutes.list, signedIn: true);

        expect(tester.takeException(), isNull);
        expect(harness.session.status, SessionStatus.signedIn);
        expect(harness.location, IncomesRoutes.list);
        expect(find.byType(IncomesScreen), findsOneWidget);
      });
    }
  });
}
