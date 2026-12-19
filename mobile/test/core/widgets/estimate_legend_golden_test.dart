import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';

const _serverLegend =
    'Esto es un aproximado. No todos los gastos aplican para tu giro '
    'comercial.';

Widget _screen(Widget legend) => Scaffold(
  body: SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.gutter),
      child: Align(alignment: Alignment.topCenter, child: legend),
    ),
  ),
);

/// RD-1.2: the legend through the golden matrix. Flag OFF pins the old
/// legend (generated before the Cobalto restyle and unchanged by it).
void main() {
  setUpAll(loadGoldenFonts);

  for (final golden in goldenMatrix(AppModule.redesignCobalto)) {
    testWidgets('legend [${golden.name}]', skip: goldenSkipReason != null, (
      tester,
    ) async {
      await pumpGolden(
        tester,
        const EstimateLegend(text: _serverLegend),
        golden,
        wrap: _screen,
      );

      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/estimate_legend_${golden.fileName}.png'),
      );
    });
  }

  final cobaltoCases = goldenMatrix(AppModule.redesignCobalto)
      .where((g) => g.enabled.contains(AppModule.redesignCobalto));
  for (final golden in cobaltoCases) {
    testWidgets(
      'legend with the CPA line [${golden.name}]',
      skip: goldenSkipReason != null,
      (tester) async {
        await pumpGolden(
          tester,
          const EstimateLegend(text: _serverLegend, showCpaNote: true),
          golden,
          wrap: _screen,
        );

        await expectLater(
          find.byType(Scaffold),
          matchesGoldenFile(
            'goldens/estimate_legend_cpa_${golden.fileName}.png',
          ),
        );
      },
    );
  }
}
