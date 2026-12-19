import 'dart:async';

import 'package:control_contable/core/router/back_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  Widget page(String label) => Builder(
    builder: (context) => TextButton(
      onPressed: () => popOrGo(context, fallback: '/fallback'),
      child: Text(label),
    ),
  );

  GoRouter routerAt(String location) => GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(path: '/fallback', builder: (_, _) => const Text('fallback')),
      GoRoute(path: '/start', builder: (_, _) => page('start')),
      GoRoute(path: '/deep', builder: (_, _) => page('deep')),
    ],
  );

  testWidgets('a first page (deep link) goes to the fallback instead of '
      'throwing', (tester) async {
    final router = routerAt('/deep');
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('deep'));
    await tester.pumpAndSettle();
    expect(find.text('fallback'), findsOneWidget);
  });

  testWidgets('a pushed page pops back to where it was opened', (tester) async {
    final router = routerAt('/start');
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    unawaited(router.push<void>('/deep'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('deep'));
    await tester.pumpAndSettle();
    expect(find.text('start'), findsOneWidget);
    expect(find.text('fallback'), findsNothing);
  });

  group('maybePopOrGo', () {
    Widget guarded({required bool canPop}) => Builder(
      builder: (context) => PopScope(
        canPop: canPop,
        child: TextButton(
          onPressed: () => maybePopOrGo(context, fallback: '/fallback'),
          child: const Text('guarded'),
        ),
      ),
    );

    GoRouter guardedAt(String location, {required bool canPop}) => GoRouter(
      initialLocation: location,
      routes: [
        GoRoute(path: '/fallback', builder: (_, _) => const Text('fallback')),
        GoRoute(path: '/start', builder: (_, _) => const Text('start')),
        GoRoute(
          path: '/form',
          builder: (_, _) => guarded(canPop: canPop),
        ),
      ],
    );

    Future<void> pushForm(WidgetTester tester, GoRouter router) async {
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      unawaited(router.push<void>('/form'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('guarded'));
      await tester.pumpAndSettle();
    }

    testWidgets("a page's guard decides: refused, it stays", (tester) async {
      await pushForm(tester, guardedAt('/start', canPop: false));

      expect(find.text('guarded'), findsOneWidget);
    });

    testWidgets('an unguarded page pops back', (tester) async {
      await pushForm(tester, guardedAt('/start', canPop: true));

      expect(find.text('start'), findsOneWidget);
    });

    testWidgets('a first page goes to the fallback', (tester) async {
      final router = guardedAt('/form', canPop: true);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.tap(find.text('guarded'));
      await tester.pumpAndSettle();

      expect(find.text('fallback'), findsOneWidget);
    });
  });
}
