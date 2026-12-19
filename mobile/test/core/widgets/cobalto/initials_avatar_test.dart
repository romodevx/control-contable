import 'package:control_contable/core/widgets/cobalto/initials_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';
import 'rows_nav_support.dart';

void main() {
  group('initialsOf', () {
    final cases = <(String?, String, String)>[
      ('Mariana López', '', 'ML'),
      ('  ana   maría  gómez ', '', 'AM'),
      ('Lumen', '', 'L'),
      ('', 'ana@example.mx', 'A'),
      (null, 'ana@example.mx', 'A'),
      ('', '', ''),
    ];
    for (final (name, fallback, expected) in cases) {
      test('"$name" (fallback "$fallback") → "$expected"', () {
        expect(initialsOf(name, fallback: fallback), expected);
      });
    }
  });

  Future<void> pumpAvatar(WidgetTester tester, CobaltoInitialsAvatar avatar) =>
      pumpGolden(tester, Scaffold(body: Center(child: avatar)), cobaltoCase());

  testWidgets('48 dp by default, decorative (hidden from screen readers)', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpAvatar(
      tester,
      const CobaltoInitialsAvatar(
        initials: 'ML',
        background: Colors.blue,
        foreground: Colors.white,
      ),
    );

    expect(
      tester.getSize(find.byType(CobaltoInitialsAvatar)),
      const Size(48, 48),
    );
    expect(find.bySemanticsLabel('ML'), findsNothing);
    semantics.dispose();
  });

  testWidgets('takes a size and a text style (the Inicio header)', (
    tester,
  ) async {
    await pumpAvatar(
      tester,
      const CobaltoInitialsAvatar(
        initials: 'ML',
        background: Colors.blue,
        foreground: Colors.white,
        size: 40,
        textStyle: TextStyle(fontSize: 14),
      ),
    );

    expect(
      tester.getSize(find.byType(CobaltoInitialsAvatar)),
      const Size(40, 40),
    );
    final text = tester.widget<Text>(find.text('ML'));
    expect(text.style?.fontSize, 14);
    expect(text.style?.color, Colors.white);
  });
}
