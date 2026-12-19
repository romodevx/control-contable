import 'package:control_contable/core/widgets/cobalto/page_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';
import 'rows_nav_support.dart';

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('a back header shows its subtitle under the title', (
    tester,
  ) async {
    await pumpCobalto(
      tester,
      CobaltoPageHeader(
        title: 'Cómo se calcula',
        subtitle: 'marzo de 2026 · Régimen 612',
        action: CobaltoHeaderAction.back,
        onAction: () {},
      ),
    );

    expect(find.text('marzo de 2026 · Régimen 612'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('marzo de 2026 · Régimen 612')).dy,
      greaterThanOrEqualTo(
        tester.getBottomLeft(find.text('Cómo se calcula')).dy,
      ),
    );
  });

  testWidgets('a trailing action sits at the end and runs', (tester) async {
    var taps = 0;
    await pumpCobalto(
      tester,
      CobaltoPageHeader(
        title: 'Cómo se calcula',
        action: CobaltoHeaderAction.back,
        onAction: () {},
        trailing: TextButton(
          onPressed: () => taps++,
          child: const Text('Tus datos'),
        ),
      ),
    );

    expect(
      tester.getTopLeft(find.text('Tus datos')).dx,
      greaterThan(tester.getTopRight(find.text('Cómo se calcula')).dx),
    );
    await tester.tap(find.text('Tus datos'));
    expect(taps, 1);
  });

  testWidgets('at text ×2 the trailing action wraps instead of pushing the '
      'header off the screen (RD-11.1)', (tester) async {
    await pumpCobalto(
      tester,
      CobaltoPageHeader(
        title: 'Cómo se calcula',
        subtitle: 'marzo de 2026 · Régimen 612',
        action: CobaltoHeaderAction.back,
        onAction: () {},
        trailing: TextButton(
          onPressed: () {},
          child: const Text('Tus datos fiscales'),
        ),
      ),
      golden: cobaltoCase(textScale: 2),
    );

    expect(tester.takeException(), isNull);
    expect(
      tester.getTopRight(find.text('Tus datos fiscales')).dx,
      lessThanOrEqualTo(tester.view.physicalSize.width),
    );
  });

  testWidgets('the title stays one heading with its subtitle apart', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpCobalto(
      tester,
      CobaltoPageHeader(
        title: 'Cómo se calcula',
        subtitle: 'Régimen 612',
        action: CobaltoHeaderAction.back,
        onAction: () {},
      ),
    );

    expect(
      tester.getSemantics(find.text('Cómo se calcula')),
      matchesSemantics(label: 'Cómo se calcula', isHeader: true),
    );
    semantics.dispose();
  });
}
