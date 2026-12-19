import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/directions/cobalto.dart';
import 'package:control_contable/core/widgets/cobalto/hero_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

const _label = 'A pagar este mes';

/// Inicio's figures (artboard): total $7,660.60 = ISR $1,875.00 + IVA
/// $5,785.60, as the server sends them, in centavos.
CobaltoHeroCard _hero({int total = 766060, VoidCallback? onDetail}) =>
    CobaltoHeroCard(
      label: _label,
      amountCents: total,
      chips: const [
        HeroChip(label: 'ISR', amountCents: 187500),
        HeroChip(label: 'IVA', amountCents: 578560),
      ],
      onDetail: onDetail,
    );

Widget _screen(Widget hero) => Scaffold(
  body: SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.gutter),
      child: hero,
    ),
  ),
);

/// The Cobalto cells of the golden matrix: the hero exists only there.
final List<GoldenCase> _cobaltoCases = goldenMatrix(AppModule.redesignCobalto)
    .where((g) => g.enabled.contains(AppModule.redesignCobalto))
    .toList();

GoldenCase _case(Brightness brightness, double scale) => _cobaltoCases
    .firstWhere((g) => g.brightness == brightness && g.textScale == scale);

Future<void> _pump(
  WidgetTester tester,
  Widget hero, {
  Brightness brightness = Brightness.light,
  double scale = 1,
}) => pumpGolden(tester, hero, _case(brightness, scale), wrap: _screen);

/// The leaf spans of the hero amount, in reading order.
List<TextSpan> _amountSpans(WidgetTester tester) {
  final rich = tester.widget<RichText>(
    find.descendant(
      of: find.byKey(CobaltoHeroCard.amountKey),
      matching: find.byType(RichText),
    ),
  );
  final leaves = <TextSpan>[];
  rich.text.visitChildren((span) {
    if (span is TextSpan && span.text != null) leaves.add(span);
    return true;
  });
  return leaves;
}

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('shows the label and the amount split into pesos and cents', (
    tester,
  ) async {
    await _pump(tester, _hero());

    expect(find.text(_label), findsOneWidget);
    final spans = _amountSpans(tester);
    expect(spans.map((s) => s.text), [r'$7,660', '.60']);
    final pesos = spans.first.style!;
    final cents = spans.last.style!;
    expect(pesos.fontFamily, 'BricolageGrotesque');
    expect(pesos.fontFeatures, contains(const FontFeature.tabularFigures()));
    expect(cents.fontFeatures, contains(const FontFeature.tabularFigures()));
    expect(cents.fontSize, lessThan(pesos.fontSize!));
  });

  testWidgets('negative amounts keep the minus sign on the pesos', (
    tester,
  ) async {
    await _pump(tester, _hero(total: -92400));

    final spans = _amountSpans(tester);
    expect(spans.map((s) => s.text), [r'−$924', '.00']);
  });

  testWidgets('the ISR and IVA chips show the server amounts', (tester) async {
    await _pump(tester, _hero());

    expect(find.text('ISR'), findsOneWidget);
    expect(find.text(r'$1,875.00'), findsOneWidget);
    expect(find.text('IVA'), findsOneWidget);
    expect(find.text(r'$5,785.60'), findsOneWidget);
  });

  testWidgets('a screen reader hears each amount as one phrase', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, _hero());

    expect(
      find.bySemanticsLabel('A pagar este mes: 7,660 pesos con 60 centavos'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('ISR: 1,875 pesos'), findsOneWidget);
    expect(
      find.bySemanticsLabel('IVA: 5,785 pesos con 60 centavos'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  for (final brightness in Brightness.values) {
    testWidgets('sits on the deep cobalt token (${brightness.name})', (
      tester,
    ) async {
      await _pump(tester, _hero(), brightness: brightness);

      final tokens = brightness == Brightness.light
          ? cobalto.light
          : cobalto.dark;
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(CobaltoHeroCard),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      expect((box.decoration as BoxDecoration).color, tokens.colors.heroBg);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }

  testWidgets('the detail action is a 44 px target that opens the detail', (
    tester,
  ) async {
    var opened = 0;
    await _pump(tester, _hero(onDetail: () => opened++));

    final action = find.byKey(CobaltoHeroCard.detailKey);
    final size = tester.getSize(action);
    expect(size.width, greaterThanOrEqualTo(AppSizes.minTarget));
    expect(size.height, greaterThanOrEqualTo(AppSizes.minTarget));
    await tester.tap(action);
    expect(opened, 1);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  });

  testWidgets('without onDetail there is no detail action', (tester) async {
    await _pump(tester, _hero());

    expect(find.byKey(CobaltoHeroCard.detailKey), findsNothing);
  });

  testWidgets('a badge sits over the label and is read with the amount', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(
      tester,
      const CobaltoHeroCard(
        label: _label,
        amountCents: 766060,
        badge: 'Incompleto',
      ),
    );

    expect(find.text('Incompleto'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Incompleto')).dy,
      lessThan(tester.getTopLeft(find.text(_label)).dy),
    );
    expect(
      find.bySemanticsLabel(
        'A pagar este mes, Incompleto: 7,660 pesos con 60 centavos',
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('notes show under the chips, in order', (tester) async {
    await _pump(
      tester,
      const CobaltoHeroCard(
        label: _label,
        amountCents: 766060,
        chips: [HeroChip(label: 'ISR', amountCents: 187500)],
        notes: ['Primera nota.', 'Segunda nota.'],
      ),
    );

    final chip = tester.getTopLeft(find.text('ISR')).dy;
    final first = tester.getTopLeft(find.text('Primera nota.')).dy;
    final second = tester.getTopLeft(find.text('Segunda nota.')).dy;
    expect(chip, lessThan(first));
    expect(first, lessThan(second));
  });

  testWidgets('the detail action can read another label', (tester) async {
    await _pump(
      tester,
      CobaltoHeroCard(
        label: _label,
        amountCents: 766060,
        onDetail: () {},
        detailLabel: 'Completa tus datos',
      ),
    );

    expect(
      find.descendant(
        of: find.byKey(CobaltoHeroCard.detailKey),
        matching: find.text('Completa tus datos'),
      ),
      findsOneWidget,
    );
    expect(find.text('Detalle'), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets('a large amount does not clip at 200% text '
        '(${brightness.name})', (tester) async {
      await _pump(
        tester,
        _hero(total: 1234567890, onDetail: () {}),
        brightness: brightness,
        scale: 2,
      );

      expect(tester.takeException(), isNull);
      final card = tester.getRect(find.byType(CobaltoHeroCard));
      final amount = tester.getRect(find.byKey(CobaltoHeroCard.amountKey));
      expect(card.left, lessThanOrEqualTo(amount.left));
      expect(card.right, greaterThanOrEqualTo(amount.right));
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.byKey(CobaltoHeroCard.amountKey),
          matching: find.byType(RichText),
        ),
      );
      expect(paragraph.didExceedMaxLines, isFalse);
    });
  }

  for (final golden in _cobaltoCases) {
    testWidgets('hero card [${golden.name}]', skip: goldenSkipReason != null, (
      tester,
    ) async {
      await pumpGolden(tester, _hero(onDetail: () {}), golden, wrap: _screen);

      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/hero_card_${golden.fileName}.png'),
      );
    });
  }
}
