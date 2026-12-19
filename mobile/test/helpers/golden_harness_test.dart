import 'dart:io';

import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/theme/directions/cobalto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

import 'golden_harness.dart';

final _greeting = Provider<String>((ref) => 'real', name: '_greeting');

class _Greeting extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      Text(ref.watch(_greeting));
}

GoldenCase _onLight() => goldenMatrix(AppModule.redesignCobalto).firstWhere(
  (g) =>
      g.enabled.contains(AppModule.redesignCobalto) &&
      g.brightness == Brightness.light &&
      g.textScale == 1,
);

void main() {
  test('the golden faces are exactly the fonts in pubspec.yaml', () {
    final pubspec = loadYaml(File('pubspec.yaml').readAsStringSync()) as Map;
    final fonts = (pubspec['flutter'] as Map)['fonts'] as List;
    final registered = <String, List<String>>{
      for (final Map<Object?, Object?> font in fonts.cast())
        '${font['family']}': [
          for (final Map<Object?, Object?> face
              in (font['fonts']! as List).cast())
            '${face['asset']}',
        ],
    };

    expect(goldenFaces, registered);
  });

  testWidgets('pumpGolden applies extra provider overrides', (tester) async {
    await pumpGolden(
      tester,
      const _Greeting(),
      _onLight(),
      overrides: [_greeting.overrideWithValue('overridden')],
    );

    expect(find.text('overridden'), findsOneWidget);
  });

  testWidgets('pumpGolden wraps the screen inside the themed app', (
    tester,
  ) async {
    await pumpGolden(
      tester,
      const Text('screen'),
      _onLight(),
      wrap: (screen) => Scaffold(key: const ValueKey('wrapper'), body: screen),
    );

    final wrapper = find.byKey(const ValueKey('wrapper'));
    expect(
      find.descendant(of: wrapper, matching: find.text('screen')),
      findsOneWidget,
    );
    expect(tester.element(wrapper).tokens, same(cobalto.light));
  });
}
