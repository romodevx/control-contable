import 'dart:async';

import 'package:control_contable/features/auth/application/sign_out.dart';
import 'package:control_contable/features/auth/presentation/sign_out_button.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// A sign-out that runs until the test lets it finish.
class _HeldSignOut implements SignOut {
  int calls = 0;
  final Completer<void> done = Completer<void>();

  @override
  Future<void> call() {
    calls++;
    return done.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<_HeldSignOut> _pump(WidgetTester tester, Widget child) async {
  final signOut = _HeldSignOut();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [signOutProvider.overrideWithValue(signOut)],
      child: MaterialApp(
        locale: const Locale('es'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: child),
      ),
    ),
  );
  return signOut;
}

void main() {
  testWidgets('a tap signs out once; repeat taps while it runs are ignored', (
    tester,
  ) async {
    final signOut = await _pump(
      tester,
      SignOutAction(
        builder: (context, {required isSigningOut, required signOut}) =>
            TextButton(
              onPressed: signOut,
              child: Text(isSigningOut ? 'saliendo' : 'salir'),
            ),
      ),
    );

    await tester.tap(find.text('salir'));
    await tester.pump();
    expect(find.text('saliendo'), findsOneWidget);
    await tester.tap(find.text('saliendo'));
    await tester.pump();
    expect(signOut.calls, 1);

    signOut.done.complete();
    await tester.pump();
    expect(find.text('salir'), findsOneWidget);
  });

  testWidgets('the button runs one sign-out for repeat taps', (tester) async {
    final signOut = await _pump(tester, const SignOutButton());

    await tester.tap(find.byType(IconButton));
    await tester.pump();
    await tester.tap(find.byType(IconButton));
    await tester.pump();

    expect(signOut.calls, 1);
    signOut.done.complete();
    await tester.pump();
  });
}
