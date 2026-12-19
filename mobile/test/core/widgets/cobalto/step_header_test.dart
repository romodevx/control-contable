import 'package:control_contable/core/theme/directions/cobalto.dart';
import 'package:control_contable/core/widgets/cobalto/step_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';
import 'rows_nav_support.dart';

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('it reads "Paso n de 3" once, as the progress', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpCobalto(tester, const CobaltoStepHeader(step: 2));

    expect(find.text('Paso 2 de 3'), findsOneWidget);
    expect(find.bySemanticsLabel('Paso 2 de 3'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the bar fills one segment per step reached', (tester) async {
    await pumpCobalto(tester, const CobaltoStepHeader(step: 2));

    final colors = cobalto.light.colors;
    final fills = tester
        .widgetList<DecoratedBox>(
          find.descendant(
            of: find.byKey(const ValueKey('step-progress')),
            matching: find.byType(DecoratedBox),
          ),
        )
        .map((box) => (box.decoration as BoxDecoration).color)
        .toList();
    expect(fills, [colors.primary, colors.primary, colors.border]);
  });

  testWidgets('back is a labeled 44 px button to the previous step', (
    tester,
  ) async {
    var back = 0;
    final semantics = tester.ensureSemantics();
    await pumpCobalto(tester, CobaltoStepHeader(step: 3, onBack: () => back++));

    final button = find.bySemanticsLabel('Regresar al paso 2');
    expect(button, findsOneWidget);
    await tester.tap(button);
    expect(back, 1);
    expectMinTarget(tester, find.byType(IconButton));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });

  testWidgets('back from the first step reads "Regresar"', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpCobalto(tester, CobaltoStepHeader(step: 1, onBack: () {}));

    expect(find.bySemanticsLabel('Regresar'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('without onBack there is no back button', (tester) async {
    await pumpCobalto(tester, const CobaltoStepHeader(step: 1));

    expect(find.byType(IconButton), findsNothing);
  });

  test('a step outside 1..total is a programming error', () {
    for (final step in [0, 4]) {
      expect(() => CobaltoStepHeader(step: step), throwsAssertionError);
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('nothing clips at text scale 2.0 (${brightness.name})', (
      tester,
    ) async {
      await pumpCobalto(
        tester,
        CobaltoStepHeader(step: 2, onBack: () {}),
        golden: cobaltoCase(brightness: brightness, textScale: 2),
      );

      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }

  cobaltoGoldens(
    'step_header',
    () => CobaltoGallery(
      children: [
        const CobaltoStepHeader(step: 1),
        CobaltoStepHeader(step: 2, onBack: () {}),
        CobaltoStepHeader(step: 3, onBack: () {}),
      ],
    ),
  );
}
