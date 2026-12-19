import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/features/home/presentation/cobalto/capture_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/widgets/cobalto/rows_nav_support.dart' show expectMinTarget;
import '../../helpers/flag_variants.dart';
import '../../helpers/golden_harness.dart';

/// The modules behind every option of the sheet.
const Set<AppModule> _captureModules = {
  AppModule.incomes,
  AppModule.expenses,
  AppModule.aiAssist,
};

/// The Cobalto cells (flag ON) with every option on.
final List<GoldenCase> _cases = [
  for (final golden in goldenMatrix(
    AppModule.redesignCobalto,
    base: _captureModules,
  ))
    if (golden.enabled.contains(AppModule.redesignCobalto)) golden,
];

GoldenCase _case({
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) => _cases.firstWhere(
  (g) => g.brightness == brightness && g.textScale == textScale,
);

/// The sheet as it sits over a screen: at the bottom, on the sheet surface.
Widget _overScreen(Widget sheet) =>
    Scaffold(body: const SizedBox.expand(), bottomSheet: sheet);

Future<void> _pump(
  WidgetTester tester, {
  GoldenCase? golden,
  Set<AppModule>? enabled,
}) {
  final base = golden ?? _case();
  return pumpGolden(
    tester,
    const CaptureSheet(),
    enabled == null
        ? base
        : (
            name: base.name,
            fileName: base.fileName,
            brightness: base.brightness,
            textScale: base.textScale,
            enabled: enabled,
          ),
    wrap: _overScreen,
  );
}

const _options = ['Gasto', 'Ingreso', 'Escanear comprobante'];

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('it offers Gasto, then Ingreso, then the scan', (tester) async {
    await _pump(tester);

    expect(find.text('¿Qué quieres capturar?'), findsOneWidget);
    final ys = [for (final o in _options) tester.getCenter(find.text(o)).dy];
    expect(ys, orderedEquals([...ys]..sort()));
  });

  testWidgetsFlagOnOff(
    'the scan shows only with module_aiassist',
    AppModule.aiAssist,
    (tester, variant) async {
      await _pump(
        tester,
        enabled: {...variant.enabled, AppModule.redesignCobalto},
      );

      expect(
        find.text('Escanear comprobante'),
        variant.isOn ? findsOneWidget : findsNothing,
      );
      expect(find.text('Gasto'), findsOneWidget);
      expect(find.text('Ingreso'), findsOneWidget);
    },
    base: {AppModule.incomes, AppModule.expenses},
  );

  testWidgets('an option whose module is off is not offered', (tester) async {
    await _pump(
      tester,
      enabled: {AppModule.redesignCobalto, AppModule.expenses},
    );

    expect(find.text('Gasto'), findsOneWidget);
    expect(find.text('Ingreso'), findsNothing);
  });

  testWidgets('the scan is hidden while expenses is off, even with aiassist', (
    tester,
  ) async {
    await _pump(
      tester,
      enabled: {
        AppModule.redesignCobalto,
        AppModule.incomes,
        AppModule.aiAssist,
      },
    );

    expect(find.text('Escanear comprobante'), findsNothing);
    expect(find.text('Gasto'), findsNothing);
    expect(find.text('Ingreso'), findsOneWidget);
  });

  testWidgets('every option is a labeled button of at least 44×44', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester);

    for (final option in _options) {
      final button = find.bySemanticsLabel(RegExp('^$option'));
      expect(
        tester.getSemantics(button),
        isSemantics(isButton: true, hasTapAction: true),
        reason: option,
      );
      expectMinTarget(tester, button);
    }
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });

  for (final brightness in Brightness.values) {
    testWidgets('nothing clips at text scale 2.0 (${brightness.name})', (
      tester,
    ) async {
      await _pump(tester, golden: _case(brightness: brightness, textScale: 2));

      expect(tester.takeException(), isNull);
      for (final option in _options) {
        expect(find.text(option), findsOneWidget);
      }
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }

  for (final golden in _cases) {
    testWidgets(
      'capture_sheet golden [${golden.name}]',
      skip: goldenSkipReason != null,
      (tester) async {
        await _pump(tester, golden: golden);

        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/capture_sheet_${golden.fileName}.png'),
        );
      },
    );
  }
}
