import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/ai_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';
import 'rows_nav_support.dart';

/// The badge on the deep-cobalt hero, as in the Capturar artboard.
class _OnHero extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.tokens.colors.heroBg,
    child: const Padding(
      padding: EdgeInsets.all(16),
      child: Align(
        alignment: Alignment.centerLeft,
        child: CobaltoAiBadge(onHero: true),
      ),
    ),
  );
}

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('it shows "IA" and reads as filled by AI', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpCobalto(tester, const CobaltoAiBadge());

    expect(find.text('IA'), findsOneWidget);
    expect(find.bySemanticsLabel('Llenado con IA'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('on the hero its wash is the heroTint token', (tester) async {
    await pumpCobalto(tester, const _OnHero());

    final wash = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(CobaltoAiBadge),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    final context = tester.element(find.byType(CobaltoAiBadge));
    expect(
      (wash.decoration as BoxDecoration).color,
      context.tokens.colors.heroTint,
    );
  });

  testWidgets('it is not a control: no tap action', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpCobalto(tester, const CobaltoAiBadge());

    expect(
      tester.getSemantics(find.byType(CobaltoAiBadge)),
      matchesSemantics(label: 'Llenado con IA'),
    );
    semantics.dispose();
  });

  for (final brightness in Brightness.values) {
    testWidgets('it reads on surface and on the hero at text scale 2.0 '
        '(${brightness.name})', (tester) async {
      await pumpGolden(
        tester,
        const CobaltoGallery(
          children: [
            Align(alignment: Alignment.centerLeft, child: CobaltoAiBadge()),
            _OnHero(),
          ],
        ),
        cobaltoCase(brightness: brightness, textScale: 2),
      );

      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }

  cobaltoGoldens(
    'ai_badge',
    () => const CobaltoGallery(
      children: [
        Align(alignment: Alignment.centerLeft, child: CobaltoAiBadge()),
        _OnHero(),
      ],
    ),
  );
}
