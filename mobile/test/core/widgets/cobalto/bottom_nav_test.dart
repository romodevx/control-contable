import 'package:control_contable/core/theme/directions/cobalto.dart';
import 'package:control_contable/core/widgets/cobalto/bottom_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';
import 'rows_nav_support.dart';

const _labels = ['Inicio', 'Movimientos', 'Capturar', 'Anual', 'Ajustes'];

/// A screen with the nav at the bottom, as the shell will place it.
class _NavScreen extends StatelessWidget {
  const new({required this.selectedIndex, this.onSelected});

  final int selectedIndex;
  final ValueChanged<int>? onSelected;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: const SizedBox.expand(),
    bottomNavigationBar: CobaltoBottomNav(
      selectedIndex: selectedIndex,
      onSelected: onSelected ?? (_) {},
    ),
  );
}

void main() {
  setUpAll(loadCobaltoFonts);

  Future<void> pumpNav(
    WidgetTester tester, {
    int selectedIndex = 0,
    ValueChanged<int>? onSelected,
    GoldenCase? golden,
  }) => pumpGolden(
    tester,
    _NavScreen(selectedIndex: selectedIndex, onSelected: onSelected),
    golden ?? cobaltoCase(),
  );

  testWidgets('five slots in order: Inicio · Movimientos · Capturar · Anual '
      '· Ajustes', (tester) async {
    await pumpNav(tester);

    final xs = [
      for (final label in _labels) tester.getCenter(find.text(label)).dx,
    ];
    expect(xs, orderedEquals([...xs]..sort()));
    expect(CobaltoNavSlot.values.map((slot) => slot.index), [0, 1, 2, 3, 4]);
    expect(CobaltoNavSlot.capturar.index, 2);
  });

  testWidgets('every slot is a labeled button that says if it is selected', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpNav(tester, selectedIndex: 1);

    for (final (index, label) in _labels.indexed) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        matchesSemantics(
          label: label,
          isButton: true,
          hasTapAction: true,
          hasSelectedState: true,
          isSelected: index == 1,
        ),
        reason: label,
      );
    }
    semantics.dispose();
  });

  testWidgets('tapping a slot reports its index, Capturar included', (
    tester,
  ) async {
    final taps = <int>[];
    await pumpNav(tester, onSelected: taps.add);

    for (final label in _labels) {
      await tester.tap(find.text(label));
    }
    expect(taps, [0, 1, 2, 3, 4]);
  });

  testWidgets('tapping the central button itself is Capturar', (tester) async {
    final taps = <int>[];
    await pumpNav(tester, onSelected: taps.add);

    await tester.tap(find.byKey(const ValueKey('capture-button')));
    expect(taps, [2]);
  });

  testWidgets('every slot is at least 44×44, the central button included', (
    tester,
  ) async {
    await pumpNav(tester);

    for (final label in _labels) {
      expectMinTarget(tester, find.bySemanticsLabel(label));
    }
    expectMinTarget(tester, find.byKey(const ValueKey('capture-button')));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  });

  testWidgets('Capturar wears the marigold ring, and only Capturar', (
    tester,
  ) async {
    await pumpNav(tester);

    final ringColor = cobalto.light.colors.captureRing;
    final ringed = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .where((box) {
          final decoration = box.decoration;
          return decoration is BoxDecoration &&
              decoration.border is Border &&
              (decoration.border! as Border).top.color == ringColor;
        });
    expect(ringed, hasLength(1));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('capture-button')),
        matching: find.byWidget(ringed.single),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the selected slot is not told by color alone', (tester) async {
    await pumpNav(tester, selectedIndex: 3);

    final selected = tester.widget<Text>(find.text('Anual')).style!;
    final other = tester.widget<Text>(find.text('Inicio')).style!;
    expect(selected.fontWeight, isNot(other.fontWeight));
    expect(selected.color, cobalto.light.colors.primary);
  });

  testWidgets('it carries no badges', (tester) async {
    await pumpNav(tester);

    expect(find.byType(Badge), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets('nothing clips at text scale 2.0 (${brightness.name})', (
      tester,
    ) async {
      await pumpNav(
        tester,
        selectedIndex: 1,
        golden: cobaltoCase(brightness: brightness, textScale: 2),
      );

      expect(tester.takeException(), isNull);
      for (final label in _labels) {
        expect(find.text(label), findsOneWidget);
      }
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }

  for (final golden in cobaltoCases) {
    testWidgets(
      'bottom_nav golden [${golden.name}]',
      skip: goldenSkipReason != null,
      (tester) async {
        await pumpNav(tester, selectedIndex: 1, golden: golden);

        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/bottom_nav_${golden.fileName}.png'),
        );
      },
    );
  }
}
