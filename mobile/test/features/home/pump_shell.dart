import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_repository.dart';
import 'package:control_contable/core/router/app_router.dart';
import 'package:control_contable/core/session/session.dart';
import 'package:control_contable/core/time/clock.dart';
import 'package:control_contable/core/widgets/cobalto/bottom_nav.dart';
import 'package:control_contable/features/auth/data/auth_repository.dart';
import 'package:control_contable/features/expenses/data/expenses_repository.dart';
import 'package:control_contable/features/incomes/data/incomes_repository.dart';
import 'package:control_contable/features/taxpayers/data/active_taxpayer_store.dart';
import 'package:control_contable/features/taxpayers/data/taxpayers_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../helpers/pump_app.dart';
import '../../helpers/session_fakes.dart';
import '../auth/auth_fakes.dart';
import '../expenses/expenses_fakes.dart';
import '../incomes/incomes_fakes.dart';
import '../taxpayers/taxpayers_fakes.dart';

/// The modules behind the shell's tabs and the Capturar sheet.
const Set<AppModule> shellModules = {
  AppModule.taxpayers,
  AppModule.incomes,
  AppModule.expenses,
};

/// The same, with the Cobalto shell on.
const Set<AppModule> cobaltoModules = {
  ...shellModules,
  AppModule.redesignCobalto,
};

/// "Now" in every shell test: 2026-10-13 12:00 in Mexico City.
final DateTime shellNow = DateTime.utc(2026, 10, 13, 18);

/// What a navigation-shell test scripts and observes: the whole app over
/// fake servers holding one taxpayer (so Home never opens the onboarding).
class ShellHarness {
  final FakeTaxpayersRepository taxpayers = FakeTaxpayersRepository();
  final FakeIncomesRepository incomes = FakeIncomesRepository();
  final FakeExpensesRepository expenses = FakeExpensesRepository();
  final FakeAuthRepository auth = FakeAuthRepository();
  final InMemoryRefreshTokenStore tokens = InMemoryRefreshTokenStore();
  final FakeTokenRotation rotation = FakeTokenRotation();

  /// The running app's providers.
  late ProviderContainer container;

  /// The current router (a new one after the shell swaps).
  GoRouter get router => container.read(appRouterProvider);

  /// The location on top (a pushed one included).
  String get location => router.state.uri.toString();

  /// The app's session.
  Session get session => container.read(sessionProvider);

  /// Boots the app with [modules] answered by `GET /v1/flags` (or the
  /// scripted [flags]), [signedIn] or not, then goes to [location].
  Future<void> pump(
    WidgetTester tester, {
    Set<AppModule> modules = cobaltoModules,
    FlagsRepository? flags,
    bool signedIn = false,
    String? location,
  }) async {
    if (signedIn) tokens.token = storedRefreshToken;
    taxpayers.taxpayers.add(taxpayer(regimes: [heldRegime('612')]));
    await pumpControlContableApp(
      tester,
      enabledModules: modules,
      flagsRepository: flags,
      refreshTokens: tokens,
      overrides: [
        taxpayersRepositoryProvider.overrideWithValue(taxpayers),
        incomesRepositoryProvider.overrideWithValue(incomes),
        expensesRepositoryProvider.overrideWithValue(expenses),
        authRepositoryProvider.overrideWithValue(auth),
        tokenRotationProvider.overrideWithValue(rotation.call),
        clockProvider.overrideWithValue(() => shellNow),
        activeTaxpayerStoreProvider.overrideWithValue(
          InMemoryActiveTaxpayerStore(),
        ),
      ],
    );
    container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    if (location != null) {
      router.go(location);
      await tester.pumpAndSettle();
    }
  }

  /// Taps the bottom nav slot labeled [label].
  Future<void> tapSlot(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(
        of: find.byType(CobaltoBottomNav),
        matching: find.text(label),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The slot the bottom nav shows selected.
  CobaltoNavSlot selectedSlot(WidgetTester tester) =>
      tester.widget<CobaltoBottomNav>(find.byType(CobaltoBottomNav)).selected;

  /// Presses the system back button (Android), as the platform sends it.
  Future<void> pressBack(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  /// Leaves the app and comes back: `GET /v1/flags` is asked again.
  Future<void> resume(WidgetTester tester) async {
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
  }
}

/// Answers each fetch with the next set in [_answers] (the last one again
/// once they run out).
class SequenceFlagsRepository implements FlagsRepository {
  /// Answers with [_answers], in order.
  new(this._answers);

  final List<Set<AppModule>> _answers;
  int _calls = 0;

  @override
  Future<Set<AppModule>> fetchEnabled() async =>
      _answers[_calls < _answers.length ? _calls++ : _answers.length - 1];
}
