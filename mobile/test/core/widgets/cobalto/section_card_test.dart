import 'package:control_contable/core/theme/directions/cobalto.dart';
import 'package:control_contable/core/widgets/cobalto/section_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';
import 'rows_nav_support.dart';

void main() {
  setUpAll(loadGoldenFonts);

  Widget card() => const CobaltoSectionCard(
    title: 'Cuenta',
    children: [
      ListTile(title: Text('Plan')),
      ListTile(title: Text('Recordatorios')),
      ListTile(title: Text('Aviso de privacidad')),
    ],
  );

  testWidgets('the title is a heading above a bordered surface card', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpCobalto(tester, card());

    expect(
      tester.getSemantics(find.text('Cuenta')),
      matchesSemantics(label: 'Cuenta', isHeader: true),
    );
    final material = tester.widget<Material>(
      find.descendant(
        of: find.byType(CobaltoSectionCard),
        matching: find.byType(Material),
      ),
    );
    final colors = cobalto.light.colors;
    expect(material.color, colors.surface);
    final shape = material.shape! as RoundedRectangleBorder;
    expect(shape.side.color, colors.border);
    expect(
      tester.getTopLeft(find.text('Cuenta')).dy,
      lessThan(tester.getTopLeft(find.text('Plan')).dy),
    );
    semantics.dispose();
  });

  testWidgets('rows are separated by dividers, none after the last', (
    tester,
  ) async {
    await pumpCobalto(tester, card());

    expect(
      find.descendant(
        of: find.byType(CobaltoSectionCard),
        matching: find.byType(Divider),
      ),
      findsNWidgets(2),
    );
  });

  testWidgets('without a title there is no heading', (tester) async {
    await pumpCobalto(
      tester,
      const CobaltoSectionCard(children: [Text('Solo')]),
    );

    expect(find.byType(CobaltoSectionHeading), findsNothing);
  });

  testWidgets('nothing clips at text scale 2.0', (tester) async {
    await pumpCobalto(tester, card(), golden: cobaltoCase(textScale: 2));

    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  });

  cobaltoGoldens('section_card', () => CobaltoGallery(children: [card()]));
}
