import 'package:control_contable/core/flags/app_module.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/flag_variants.dart';

void main() {
  test('a flag runs ON and OFF, on top of the same base modules', () {
    final variants = flagVariants(
      AppModule.redesignCobalto,
      base: {AppModule.auth, AppModule.redesignCobalto},
    );

    expect(variants.map((v) => v.name), [
      'module_redesign_cobalto ON',
      'module_redesign_cobalto OFF',
    ]);
    expect(variants.map((v) => v.isOn), [true, false]);
    expect(variants.first.enabled, {AppModule.auth, AppModule.redesignCobalto});
    expect(variants.last.enabled, {AppModule.auth});
  });

  group('testWidgetsFlagOnOff registers one widget test per state', () {
    final seen = <bool>[];
    // Checked after the group, in any order the runner picks
    // (--test-randomize-ordering-seed).
    tearDownAll(() => expect(seen, unorderedEquals([true, false])));
    testWidgetsFlagOnOff('records the state', AppModule.redesignCobalto, (
      tester,
      variant,
    ) async {
      seen.add(variant.isOn);
      expect(variant.enabled.contains(AppModule.redesignCobalto), variant.isOn);
    });
  });
}
