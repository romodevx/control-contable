import 'package:control_contable/api/generated/models/annual_computed_section_kind.dart';
import 'package:control_contable/core/widgets/cobalto/hero_card.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/annual/annual_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tax_engine/estimate_fixtures.dart' show fixtureTaxpayerId;
import 'annual_fixtures.dart';
import 'pump_annual.dart';

final String _pfBreakdown = AnnualRoutes.breakdown(
  fixtureTaxpayerId,
  2026,
  AnnualComputedSectionKind.pfArt152,
);

final Finder _headline = find.byKey(const ValueKey('annual-headline'));

Finder _inHeadline(Finder finder) =>
    find.descendant(of: _headline, matching: finder);

/// A tall phone, so the whole page is built without scrolling.
void _tall(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(400, 3200)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  late AnnualHarness harness;

  setUp(() => harness = AnnualHarness());

  group('DetalleAnual (RD-8.2), flag ON', () {
    testWidgets('the Cobalto header, the balance hero and its deadline', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(tester, redesign: true);

      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Declaración anual 2026'), findsOneWidget);
      expect(find.bySemanticsLabel('Regresar'), findsOneWidget);
      expect(_inHeadline(find.byType(CobaltoHeroCard)), findsOneWidget);
      expect(_inHeadline(find.text('Saldo a favor')), findsOneWidget);
      expect(_inHeadline(find.text('Estimado')), findsOneWidget);
      expect(
        _inHeadline(find.text(r'$9,408.00', findRichText: true)),
        findsOneWidget,
      );
      expect(
        _inHeadline(find.text('Vence el 30 de abril de 2027')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('annual-section-pf_art152')),
        findsOneWidget,
      );
    });

    testWidgets("the server's balance is shown verbatim, even when the "
        "figures don't add up", (tester) async {
      _tall(tester);
      await harness.pump(
        tester,
        redesign: true,
        reply: annualEstimateFrom(
          annualEstimateJson(
            sections: [sectionJson(tax: annualTaxJson(balanceCents: 123456))],
          ),
        ),
      );

      expect(
        _inHeadline(find.text(r'$1,234.56', findRichText: true)),
        findsOneWidget,
      );
      expect(
        _inHeadline(find.text(r'$9,408.00', findRichText: true)),
        findsNothing,
      );
    });

    testWidgets('the legend, with the CPA note, sits right under the hero', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(tester, redesign: true);

      final legend = find.byType(EstimateLegend);
      expect(legend, findsOneWidget);
      expect(find.text(annualLegendText), findsOneWidget);
      expect(
        find.text('Valídalo con tu contador antes de pagar.'),
        findsOneWidget,
      );
      final gap =
          tester.getTopLeft(legend).dy - tester.getBottomLeft(_headline).dy;
      expect(gap, inInclusiveRange(0, 24));
    });

    testWidgets('"Ver cómo se calculó" on the hero opens the breakdown', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(tester, redesign: true);

      await tester.tap(_inHeadline(find.byKey(CobaltoHeroCard.detailKey)));
      await tester.pumpAndSettle();

      expect(harness.location, _pfBreakdown);
    });

    testWidgets('a11y: heading and guidelines', (tester) async {
      final semantics = tester.ensureSemantics();
      await harness.pump(tester, redesign: true);

      expect(
        tester.getSemantics(find.text('Declaración anual 2026')),
        matchesSemantics(label: 'Declaración anual 2026', isHeader: true),
      );
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  });

  group('DetalleAnual at larger text (RD-8.2), flag ON', () {
    for (final scale in [1.3, 2.0]) {
      testWidgets('a11y at text ×$scale: guidelines on the hero, rows and '
          'CTAs, and the legend right after the hero', (tester) async {
        final semantics = tester.ensureSemantics();
        _tall(tester);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await harness.pump(tester, redesign: true);

        final blocks = [
          for (final block
              in tester
                  .widget<Column>(
                    find
                        .ancestor(of: _headline, matching: find.byType(Column))
                        .first,
                  )
                  .children)
            (block as Semantics).child!,
        ];
        final hero = blocks.indexWhere(
          (b) => b.key == const ValueKey('annual-headline'),
        );
        expect(hero, isNonNegative);
        expect(blocks[hero + 1], isA<EstimateLegend>());
        final gap =
            tester.getTopLeft(find.byType(EstimateLegend)).dy -
            tester.getBottomLeft(_headline).dy;
        expect(gap, inInclusiveRange(0, 24));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        semantics.dispose();
      });
    }
  });

  group('annual breakdown (RD-8.2), flag ON', () {
    testWidgets('the Cobalto header and the steps as an equation, each '
        'amount as sent', (tester) async {
      _tall(tester);
      await harness.pump(tester, redesign: true, location: _pfBreakdown);

      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Cómo se calculó'), findsOneWidget);
      expect(find.text('Declaración anual 2026'), findsOneWidget);
      expect(find.text('Paso a paso'), findsOneWidget);
      for (var seq = 1; seq <= 8; seq++) {
        expect(find.byKey(ValueKey('line-$seq')), findsOneWidget);
      }
      expect(
        find.bySemanticsLabel(RegExp('^igual a Saldo a favor: ')),
        findsOneWidget,
      );
    });

    testWidgets('the legend sits right under the steps', (tester) async {
      _tall(tester);
      await harness.pump(tester, redesign: true, location: _pfBreakdown);

      final lines = find.byKey(const ValueKey('annual-lines'));
      final legend = find.byType(EstimateLegend);
      expect(legend, findsOneWidget);
      final gap = tester.getTopLeft(legend).dy - tester.getBottomLeft(lines).dy;
      expect(gap, inInclusiveRange(0, 24));
    });

    testWidgets('back returns to the annual estimate', (tester) async {
      _tall(tester);
      await harness.pump(tester, redesign: true);
      await tester.tap(_inHeadline(find.byKey(CobaltoHeroCard.detailKey)));
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('Regresar'));
      await tester.pumpAndSettle();

      expect(harness.location, AnnualRoutes.estimate);
    });
  });

  testWidgets('flag OFF: the old annual estimate and breakdown, unchanged', (
    tester,
  ) async {
    _tall(tester);
    await harness.pump(tester);

    expect(find.widgetWithText(AppBar, 'Declaración anual'), findsOneWidget);
    expect(find.byType(CobaltoHeroCard), findsNothing);
  });
}
