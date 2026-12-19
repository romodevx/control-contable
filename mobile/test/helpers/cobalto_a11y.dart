import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opens one Cobalto screen with the redesign ON in [brightness] (an app
/// harness may ignore it: the sweep also sets the platform brightness the
/// app theme follows).
typedef CobaltoScreenOpener = Future<void> Function(
  WidgetTester tester,
  Brightness brightness,
);

/// The text scale of the sweep: the plan's "system text scaling up to 200%"
/// (PLAN-redesign-cobalto §2).
const double cobaltoSweepScale = 2;

/// A tall phone at 390 dp wide, so most of a screen is laid out and checked
/// without scrolling.
const Size _sweepSize = Size(390, 2400);

/// Runs the four platform guidelines the plan asks of every Cobalto screen
/// (§2, RD-11.1): Android 48 dp, iOS 44 pt and labeled tap targets, and
/// text contrast (4.5:1, 3:1 for large text).
Future<void> expectCobaltoGuidelines(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

/// Registers the RD-11.1 sweep for [screen]: opened by [open] at text
/// ×[cobaltoSweepScale], then checked with [expectCobaltoGuidelines] and for
/// layout errors in light and again in dark.
void cobaltoA11ySweep(String screen, CobaltoScreenOpener open) {
  for (final brightness in Brightness.values) {
    testWidgets('$screen at text ×$cobaltoSweepScale (${brightness.name}): '
        'targets, labels, contrast and no overflow', (tester) async {
      final semantics = tester.ensureSemantics();
      tester.view
        ..physicalSize = _sweepSize
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = cobaltoSweepScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await open(tester, brightness);
      // Some harnesses boot in light; the app theme follows the platform.
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        Theme.of(tester.element(find.byType(Scaffold).last)).brightness,
        brightness,
      );
      await expectCobaltoGuidelines(tester);
      semantics.dispose();
    });
  }
}
