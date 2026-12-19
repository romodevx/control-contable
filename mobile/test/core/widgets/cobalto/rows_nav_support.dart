import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

/// Loads the bundled faces and the Material icon font (the harness loads
/// only the text faces, so icons would draw as boxes); call from
/// `setUpAll`.
Future<void> loadCobaltoFonts() async {
  await loadGoldenFonts();
  final icons = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

/// The Cobalto cells of the golden matrix (flag ON): light and dark × text
/// scale 1.0 and 2.0, at 390 px wide.
final List<GoldenCase> cobaltoCases = [
  for (final golden in goldenMatrix(AppModule.redesignCobalto))
    if (golden.enabled.contains(AppModule.redesignCobalto)) golden,
];

/// The Cobalto cell for [brightness] at [textScale].
GoldenCase cobaltoCase({
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) => cobaltoCases.firstWhere(
  (golden) => golden.brightness == brightness && golden.textScale == textScale,
);

/// Pumps [child] in a scrolling Cobalto screen (gutters on both sides) under
/// [golden] (default: light, text ×1).
Future<void> pumpCobalto(
  WidgetTester tester,
  Widget child, {
  GoldenCase? golden,
}) => pumpGolden(
  tester,
  CobaltoGallery(children: [child]),
  golden ?? cobaltoCase(),
);

/// A Cobalto screen that stacks [children] with the screen gutters, as the
/// widgets sit on a real screen.
class CobaltoGallery extends StatelessWidget {
  /// Stacks [children].
  const new({required this.children, super.key});

  /// The widgets drawn, top to bottom.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        children: [
          for (final child in children)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter,
                vertical: AppSpacing.xs,
              ),
              child: child,
            ),
        ],
      ),
    ),
  );
}

/// Registers one golden test per [cobaltoCases] cell drawing [build] and
/// comparing it with `goldens/<name>_<cell>.png`.
void cobaltoGoldens(String name, Widget Function() build) {
  for (final golden in cobaltoCases) {
    testWidgets(
      '$name golden [${golden.name}]',
      skip: goldenSkipReason != null,
      (tester) async {
        await pumpGolden(tester, build(), golden);

        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/${name}_${golden.fileName}.png'),
        );
      },
    );
  }
}

/// Fails when [finder]'s widget is smaller than the 44×44 house target.
void expectMinTarget(WidgetTester tester, Finder finder) {
  final size = tester.getSize(finder);
  expect(size.width, greaterThanOrEqualTo(AppSizes.minTarget));
  expect(size.height, greaterThanOrEqualTo(AppSizes.minTarget));
}
