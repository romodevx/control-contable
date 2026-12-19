import 'package:control_contable/core/theme/directions/cobalto.dart';
import 'package:control_contable/core/widgets/cobalto/movement_row.dart';
import 'package:control_contable/core/widgets/cobalto/section_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';
import 'rows_nav_support.dart';

void main() {
  setUpAll(loadGoldenFonts);

  Widget income({VoidCallback? onOpen}) => CobaltoMovementRow(
    kind: MovementKind.income,
    title: 'Honorarios diseño web',
    subtitle: 'Grupo Altavista',
    amountCents: 1800000,
    hasReceipt: true,
    onOpen: onOpen ?? () {},
  );

  Widget expense() => CobaltoMovementRow(
    kind: MovementKind.expense,
    title: 'Papelería Lumen',
    subtitle: 'Papelería y oficina',
    amountCents: 145000,
    onOpen: () {},
  );

  Color amountColor(WidgetTester tester, String amount) =>
      tester.widget<Text>(find.text(amount)).style!.color!;

  testWidgets('an income shows a plus sign and the income color', (
    tester,
  ) async {
    await pumpCobalto(tester, income());

    expect(find.text(r'+$18,000.00'), findsOneWidget);
    expect(amountColor(tester, r'+$18,000.00'), cobalto.light.colors.income);
  });

  testWidgets('an expense shows a minus sign and the expense color', (
    tester,
  ) async {
    await pumpCobalto(tester, expense());

    expect(find.text(r'−$1,450.00'), findsOneWidget);
    expect(amountColor(tester, r'−$1,450.00'), cobalto.light.colors.expense);
  });

  testWidgets('the kind is never told by color alone: sign, icon and words', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpCobalto(tester, Column(children: [income(), expense()]));

    final incomeIcon = tester.widget<Icon>(
      find
          .descendant(
            of: find.byWidgetPredicate(
              (w) => w is CobaltoMovementRow && w.kind == MovementKind.income,
            ),
            matching: find.byType(Icon),
          )
          .first,
    );
    final expenseIcon = tester.widget<Icon>(
      find
          .descendant(
            of: find.byWidgetPredicate(
              (w) => w is CobaltoMovementRow && w.kind == MovementKind.expense,
            ),
            matching: find.byType(Icon),
          )
          .first,
    );
    expect(incomeIcon.icon, isNot(expenseIcon.icon));
    expect(
      tester.getSemantics(find.byType(CobaltoMovementRow).first),
      matchesSemantics(
        label:
            'Ingreso. Honorarios diseño web. Grupo Altavista. '
            'Más 18,000 pesos. Con comprobante',
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.byType(CobaltoMovementRow).last),
      matchesSemantics(
        label: 'Gasto. Papelería Lumen. Papelería y oficina. Menos 1,450 pesos',
        isButton: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('a deletable row offers the delete as a named screen-reader '
      'action', (tester) async {
    final semantics = tester.ensureSemantics();
    var deleted = 0;
    await pumpCobalto(
      tester,
      CobaltoMovementRow(
        kind: MovementKind.expense,
        title: 'Gasolina',
        amountCents: 95001,
        onOpen: () {},
        deleteLabel: 'Eliminar gasto: Gasolina',
        onDelete: () => deleted++,
      ),
    );

    final node = tester.getSemantics(find.byType(CobaltoMovementRow));
    final action = node.getSemanticsData().customSemanticsActionIds!.single;
    node.owner!.performAction(node.id, SemanticsAction.customAction, action);
    expect(
      CustomSemanticsAction.getAction(action)!.label,
      'Eliminar gasto: Gasolina',
    );
    expect(deleted, 1);
    semantics.dispose();
  });

  testWidgets('tapping the row opens the record; the row is a 44 px target', (
    tester,
  ) async {
    var opened = 0;
    await pumpCobalto(tester, income(onOpen: () => opened++));

    await tester.tap(find.text('Honorarios diseño web'));
    expect(opened, 1);
    expectMinTarget(tester, find.byType(CobaltoMovementRow));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  });

  testWidgets('the amount is the server figure, formatted, never derived', (
    tester,
  ) async {
    await pumpCobalto(
      tester,
      CobaltoMovementRow(
        kind: MovementKind.expense,
        title: 'Gasolina',
        amountCents: 95001,
        onOpen: () {},
      ),
    );

    expect(find.text(r'−$950.01'), findsOneWidget);
  });

  testWidgets('at text ×1 the amount sits beside the title', (tester) async {
    await pumpCobalto(tester, income());

    expect(
      tester.getTopLeft(find.text(r'+$18,000.00')).dx,
      greaterThan(tester.getTopRight(find.text('Honorarios diseño web')).dx),
    );
  });

  testWidgets('at text ×2 the amount moves under the words, which keep '
      'their width (no mid-word breaks)', (tester) async {
    await pumpCobalto(tester, income(), golden: cobaltoCase(textScale: 2));

    final amountTop = tester.getTopLeft(find.text(r'+$18,000.00')).dy;
    expect(
      amountTop,
      greaterThanOrEqualTo(
        tester.getBottomLeft(find.text('Honorarios diseño web')).dy,
      ),
    );
    final title = tester.getSize(find.text('Honorarios diseño web'));
    expect(title.width, greaterThan(200));
  });

  for (final brightness in Brightness.values) {
    testWidgets('nothing clips at text scale 2.0 (${brightness.name})', (
      tester,
    ) async {
      await pumpCobalto(
        tester,
        CobaltoSectionCard(children: [income(), expense()]),
        golden: cobaltoCase(brightness: brightness, textScale: 2),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Honorarios diseño web'), findsOneWidget);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }

  cobaltoGoldens(
    'movement_row',
    () => CobaltoGallery(
      children: [
        CobaltoSectionCard(
          children: [
            income(),
            expense(),
            CobaltoMovementRow(
              kind: MovementKind.expense,
              title: 'Internet y teléfono con un concepto muy largo',
              subtitle: 'Servicios',
              amountCents: 68900,
              hasReceipt: true,
              onOpen: () {},
            ),
          ],
        ),
      ],
    ),
  );
}
