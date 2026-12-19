import 'package:control_contable/core/widgets/cobalto/bottom_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';
import 'rows_nav_support.dart';

const _labels = ['Inicio', 'Movimientos', 'Capturar', 'Anual', 'Ajustes'];

/// Android's 48 dp target, the stricter of the two platform guidelines.
const double _androidTarget = 48;

/// Targets of the Cobalto bottom nav with the test font (no golden fonts
/// loaded): its glyph metrics are tighter than the bundled fonts', so a
/// slot that relies on its content alone falls below 48 dp. RD-11.1.
void main() {
  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('at text ×$scale every slot is at least 48×48 and the nav '
        'meets the Android, iOS and labeled target guidelines', (tester) async {
      final semantics = tester.ensureSemantics();
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpGolden(
        tester,
        Scaffold(
          body: const SizedBox.expand(),
          bottomNavigationBar: CobaltoBottomNav(
            selected: CobaltoNavSlot.inicio,
            onSelected: (_) {},
          ),
        ),
        cobaltoCase(),
      );

      for (final label in _labels) {
        final size = tester.getSize(find.bySemanticsLabel(label));
        expect(size.width, greaterThanOrEqualTo(_androidTarget), reason: label);
        expect(
          size.height,
          greaterThanOrEqualTo(_androidTarget),
          reason: label,
        );
      }
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  }
}
