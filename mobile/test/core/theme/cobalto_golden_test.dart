import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_harness.dart';

/// RD-0.5 smoke: one sample screen (heading, amount, body, legend, button)
/// through the whole golden matrix, so the faces, the variable weights and
/// both directions are pinned before any Cobalto screen exists. Flag OFF is
/// the default direction, unchanged.
void main() {
  setUpAll(loadGoldenFonts);

  for (final golden in goldenMatrix(AppModule.redesignCobalto)) {
    testWidgets(
      'sample screen [${golden.name}]',
      skip: goldenSkipReason != null,
      (tester) async {
        await pumpGolden(tester, const _SampleScreen(), golden);

        await expectLater(
          find.byType(_SampleScreen),
          matchesGoldenFile('goldens/sample_screen_${golden.fileName}.png'),
        );
      },
    );
  }

  test('the matrix covers both flag states, brightnesses and text scales', () {
    final matrix = goldenMatrix(AppModule.redesignCobalto);

    expect(matrix, hasLength(8));
    expect(matrix.map((g) => g.fileName).toSet(), hasLength(8));
    expect(matrix.map((g) => g.textScale).toSet(), {1.0, 2.0});
    expect(matrix.map((g) => g.brightness).toSet(), Brightness.values.toSet());
    expect(
      matrix.where((g) => g.enabled.contains(AppModule.redesignCobalto)),
      hasLength(4),
    );
  });
}

class _SampleScreen extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            Text('Inicio', style: text.headlineMedium),
            const SizedBox(height: AppSpacing.md),
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.heroBg,
                borderRadius: BorderRadius.circular(tokens.radii.card),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Impuestos estimados de enero',
                      style: text.bodyMedium?.copyWith(color: colors.heroMuted),
                    ),
                    Text(
                      r'$7,660.60',
                      style: text.displayLarge?.copyWith(
                        color: colors.heroText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.legendBg,
                borderRadius: BorderRadius.circular(tokens.radii.control),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Text(
                  'Estimación informativa. No sustituye tu declaración.',
                  style: text.bodySmall?.copyWith(color: colors.legendText),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Este mes', style: text.titleMedium),
            Text(
              'Ingresos cobrados 0123456789 y gastos pagados del periodo.',
              style: text.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton(onPressed: () {}, child: const Text('Capturar')),
          ],
        ),
      ),
    );
  }
}
