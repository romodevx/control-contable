import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/theme/directions/cobalto.dart';
import 'package:control_contable/core/theme/directions/confianza_sobria.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';
import '../../helpers/pump_form.dart';

void main() {
  setUpAll(loadGoldenFonts);
  cobaltoLegendTests();

  for (final brightness in Brightness.values) {
    testWidgets('the legend reads in full on its tinted block '
        '(${brightness.name})', (tester) async {
      await pumpForm(tester, const EstimateLegend(), brightness: brightness);

      expect(
        find.text(
          'Esto es un aproximado. No todos los gastos aplican para tu giro '
          'comercial.',
        ),
        findsOneWidget,
      );
      final tokens = brightness == Brightness.light
          ? confianzaSobria.light
          : confianzaSobria.dark;
      final box = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byType(EstimateLegend),
          matching: find.byType(DecoratedBox),
        ),
      );
      expect((box.decoration as BoxDecoration).color, tokens.colors.legendBg);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }
}

/// The Cobalto cells (RD-1.2): the same widget, read through the Cobalto
/// tokens, plus the optional CPA line.
final Iterable<GoldenCase> _cobaltoCases = goldenMatrix(
  AppModule.redesignCobalto,
).where((g) => g.enabled.contains(AppModule.redesignCobalto));

const _serverLegend = 'Leyenda enviada por el servidor.';
const _cpaNote = 'Valídalo con tu contador antes de pagar.';

Widget _inScaffold(Widget legend) => Scaffold(body: legend);

void cobaltoLegendTests() {
  group('Cobalto legend block', () {
    for (final golden in _cobaltoCases) {
      testWidgets('reads only the server text in legend colors, at least '
          '14 sp [${golden.name}]', (tester) async {
        await pumpGolden(
          tester,
          const EstimateLegend(text: _serverLegend, showCpaNote: true),
          golden,
          wrap: _inScaffold,
        );

        final colors = golden.brightness == Brightness.light
            ? cobalto.light.colors
            : cobalto.dark.colors;
        expect(find.text(_serverLegend), findsOneWidget);
        expect(find.text(_cpaNote), findsOneWidget);
        final box = tester.widget<DecoratedBox>(
          find
              .descendant(
                of: find.byType(EstimateLegend),
                matching: find.byType(DecoratedBox),
              )
              .first,
        );
        expect((box.decoration as BoxDecoration).color, colors.legendBg);
        // Only legendText ever sits on the tint (never muted).
        final texts = tester.widgetList<Text>(
          find.descendant(
            of: find.byType(EstimateLegend),
            matching: find.byType(Text),
          ),
        );
        for (final text in texts) {
          expect(text.style?.color, colors.legendText, reason: text.data);
          expect(text.style?.fontSize, greaterThanOrEqualTo(14));
        }
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      });
    }

    testWidgets('the CPA line is opt-in', (tester) async {
      await pumpGolden(
        tester,
        const EstimateLegend(text: _serverLegend),
        _cobaltoCases.first,
        wrap: _inScaffold,
      );

      expect(find.text(_cpaNote), findsNothing);
    });

    testWidgets('is one screen-reader stop, legend then CPA line', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpGolden(
        tester,
        const EstimateLegend(text: _serverLegend, showCpaNote: true),
        _cobaltoCases.first,
        wrap: _inScaffold,
      );

      expect(
        find.bySemanticsLabel('$_serverLegend\n$_cpaNote'),
        findsOneWidget,
      );
      semantics.dispose();
    });
  });
}
