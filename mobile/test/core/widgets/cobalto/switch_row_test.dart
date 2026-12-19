import 'package:control_contable/core/widgets/cobalto/section_card.dart';
import 'package:control_contable/core/widgets/cobalto/switch_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';
import 'rows_nav_support.dart';

void main() {
  setUpAll(loadGoldenFonts);

  Widget row({bool value = true, ValueChanged<bool>? onChanged}) =>
      CobaltoSwitchRow(
        title: 'Recordatorios',
        subtitle: 'Te avisamos el día 10 de cada mes',
        value: value,
        onChanged: onChanged,
      );

  testWidgets('title, subtitle and state are read as one toggle', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpCobalto(tester, row(onChanged: (_) {}));

    expect(
      tester.getSemantics(find.byType(CobaltoSwitchRow)),
      matchesSemantics(
        label: 'Recordatorios\nTe avisamos el día 10 de cada mes',
        hasToggledState: true,
        isToggled: true,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('tapping anywhere on the row flips the value', (tester) async {
    final changes = <bool>[];
    await pumpCobalto(tester, row(onChanged: changes.add));

    await tester.tap(find.text('Recordatorios'));
    await tester.tap(find.byType(Switch));
    expect(changes, [false, false]);
  });

  testWidgets('without onChanged the row is disabled', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpCobalto(tester, row(value: false));

    final node = tester.getSemantics(find.byType(CobaltoSwitchRow));
    expect(
      node,
      matchesSemantics(
        label: 'Recordatorios\nTe avisamos el día 10 de cada mes',
        hasToggledState: true,
        hasEnabledState: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('the row and the switch are 44 px targets', (tester) async {
    await pumpCobalto(tester, row(onChanged: (_) {}));

    expectMinTarget(tester, find.byType(CobaltoSwitchRow));
    expectMinTarget(tester, find.byType(Switch));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  });

  for (final brightness in Brightness.values) {
    testWidgets('nothing clips at text scale 2.0 (${brightness.name})', (
      tester,
    ) async {
      await pumpCobalto(
        tester,
        CobaltoSectionCard(children: [row(onChanged: (_) {})]),
        golden: cobaltoCase(brightness: brightness, textScale: 2),
      );

      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }

  cobaltoGoldens(
    'switch_row',
    () => CobaltoGallery(
      children: [
        CobaltoSectionCard(
          title: 'Cuenta',
          children: [
            row(onChanged: (_) {}),
            CobaltoSwitchRow(
              title: 'Asistente con IA',
              subtitle: 'Apagado',
              value: false,
              onChanged: (_) {},
            ),
            const CobaltoSwitchRow(title: 'Sin permiso', value: false),
          ],
        ),
      ],
    ),
  );
}
