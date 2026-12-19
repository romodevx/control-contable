import 'package:control_contable/core/widgets/cobalto/confidence_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';
import 'rows_nav_support.dart';

void main() {
  setUpAll(loadCobaltoFonts);

  group('ConfidenceLevel.fromScore', () {
    // Thresholds are the caller's (the AI contract), never the widget's.
    const thresholds = ConfidenceThresholds(high: 0.9, medium: 0.6);

    test('at or above high is alta', () {
      expect(ConfidenceLevel.fromScore(0.9, thresholds), ConfidenceLevel.high);
      expect(ConfidenceLevel.fromScore(1, thresholds), ConfidenceLevel.high);
    });

    test('at or above medium, below high, is media', () {
      expect(
        ConfidenceLevel.fromScore(0.6, thresholds),
        ConfidenceLevel.medium,
      );
      expect(
        ConfidenceLevel.fromScore(0.89, thresholds),
        ConfidenceLevel.medium,
      );
    });

    test('below medium is baja', () {
      expect(ConfidenceLevel.fromScore(0.59, thresholds), ConfidenceLevel.low);
      expect(ConfidenceLevel.fromScore(0, thresholds), ConfidenceLevel.low);
    });

    test('other thresholds move the bands', () {
      const strict = ConfidenceThresholds(high: 0.99, medium: 0.95);
      expect(ConfidenceLevel.fromScore(0.97, strict), ConfidenceLevel.medium);
    });

    test('medium above high is a programming error', () {
      double medium() => 0.95;
      expect(
        () => ConfidenceThresholds(high: 0.9, medium: medium()),
        throwsAssertionError,
      );
    });
  });

  const levels = {
    ConfidenceLevel.high: ('Alta', 'Confianza alta'),
    ConfidenceLevel.medium: ('Media', 'Confianza media'),
    ConfidenceLevel.low: ('Baja', 'Confianza baja'),
  };

  for (final MapEntry(key: level, value: (shown, spoken)) in levels.entries) {
    testWidgets('$level shows "$shown" with its own icon, read "$spoken"', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpCobalto(tester, CobaltoConfidenceChip(level: level));

      expect(find.text(shown), findsOneWidget);
      expect(find.byType(Icon), findsOneWidget);
      expect(
        tester.getSemantics(find.byType(CobaltoConfidenceChip)),
        matchesSemantics(label: spoken),
      );
      semantics.dispose();
    });
  }

  testWidgets('each level has a distinct icon (never color alone)', (
    tester,
  ) async {
    await pumpCobalto(
      tester,
      const Column(
        children: [
          CobaltoConfidenceChip(level: ConfidenceLevel.high),
          CobaltoConfidenceChip(level: ConfidenceLevel.medium),
          CobaltoConfidenceChip(level: ConfidenceLevel.low),
        ],
      ),
    );

    final icons = tester
        .widgetList<Icon>(find.byType(Icon))
        .map((icon) => icon.icon)
        .toSet();
    expect(icons, hasLength(3));
  });

  for (final brightness in Brightness.values) {
    testWidgets('nothing clips at text scale 2.0 (${brightness.name})', (
      tester,
    ) async {
      await pumpGolden(
        tester,
        const CobaltoGallery(
          children: [
            CobaltoConfidenceChip(level: ConfidenceLevel.high),
            CobaltoConfidenceChip(level: ConfidenceLevel.medium),
            CobaltoConfidenceChip(level: ConfidenceLevel.low),
          ],
        ),
        cobaltoCase(brightness: brightness, textScale: 2),
      );

      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }

  cobaltoGoldens(
    'confidence_chip',
    () => const CobaltoGallery(
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            CobaltoConfidenceChip(level: ConfidenceLevel.high),
            CobaltoConfidenceChip(level: ConfidenceLevel.medium),
            CobaltoConfidenceChip(level: ConfidenceLevel.low),
          ],
        ),
      ],
    ),
  );
}
