import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/core/widgets/cobalto/movement_row.dart';
import 'package:control_contable/features/expenses/presentation/cobalto/expense_detail_screen.dart';
import 'package:control_contable/features/expenses/presentation/expenses_screen.dart';
import 'package:control_contable/features/home/home_routes.dart';
import 'package:control_contable/features/incomes/presentation/income_edit_screen.dart';
import 'package:control_contable/features/incomes/presentation/incomes_screen.dart';
import 'package:control_contable/features/movements/presentation/movements_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../expenses/expenses_fakes.dart';
import '../home/pump_shell.dart';
import '../incomes/incomes_fakes.dart';

/// The month shown: October 2026 (the shell's "now" is 2026-10-13).
void _seedOctober(ShellHarness harness) {
  harness.incomes.incomes.addAll([
    income(
      id: 'i-13',
      collectedOn: '2026-10-13',
      description: 'Honorarios diseño web',
      amountCents: 1800000,
      ivaCents: 288000,
    ),
    income(
      id: 'i-05',
      description: 'Mantenimiento web',
      amountCents: 600000,
      ivaCents: 96000,
    ),
  ]);
  harness.expenses.expenses.addAll([
    expense(
      id: 'e-13',
      paidOn: '2026-10-13',
      description: 'Papelería Lumen',
      amountCents: 145000,
      ivaCents: 23200,
    ),
    expense(
      id: 'e-08',
      paidOn: '2026-10-08',
      description: 'Gasolina',
      amountCents: 95000,
      ivaCents: 15200,
      hasCfdi: false,
    ),
  ]);
}

/// The titles of the rows on screen, top to bottom.
List<String> _rowTitles(WidgetTester tester) => [
  for (final row in tester.widgetList<CobaltoMovementRow>(
    find.byType(CobaltoMovementRow),
  ))
    row.title,
];

void main() {
  late ShellHarness harness;

  setUp(() => harness = ShellHarness());

  /// Opens the tab on a phone tall enough to build every seeded row.
  Future<void> open(WidgetTester tester, {Set<AppModule>? modules}) {
    tester.view
      ..physicalSize = const Size(390, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return harness.pump(
      tester,
      modules: modules ?? cobaltoModules,
      location: CobaltoTabRoutes.movements,
    );
  }

  group('RD-4.1 the merged list', () {
    testWidgets('is tab-native: no app bar of its own, no FAB, no old lists', (
      tester,
    ) async {
      _seedOctober(harness);
      await open(tester);

      expect(find.byType(MovementsScreen), findsOneWidget);
      expect(find.byType(AppBar), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.byType(IncomesScreen), findsNothing);
      expect(find.byType(ExpensesScreen), findsNothing);
    });

    testWidgets('shows incomes and expenses newest first, an income first '
        'on a shared day, under day headings', (tester) async {
      _seedOctober(harness);
      await open(tester);

      expect(_rowTitles(tester), [
        'Honorarios diseño web',
        'Papelería Lumen',
        'Gasolina',
        'Mantenimiento web',
      ]);
      expect(find.text('Hoy'), findsOneWidget);
      expect(find.text('8 oct'), findsOneWidget);
      expect(find.text('5 oct'), findsOneWidget);
    });

    testWidgets('each row shows the document total the server sends', (
      tester,
    ) async {
      _seedOctober(harness);
      await open(tester);

      // total_cents: the figure on the invoice or receipt, IVA included.
      expect(find.text(r'+$20,880.00'), findsOneWidget);
      expect(find.text(r'−$1,682.00'), findsOneWidget);
      expect(find.text(r'+$18,000.00'), findsNothing);
      expect(find.text(r'−$1,450.00'), findsNothing);
    });

    testWidgets('a row shows total_cents as is: the client adds nothing', (
      tester,
    ) async {
      // A total that is not amount + IVA (10,000 + 1,600 and 500 + 80 by
      // default) proves where the figure comes from.
      harness.incomes.incomes.add(
        income(description: 'Honorarios', totalCents: 1234500),
      );
      harness.expenses.expenses.add(
        expense(description: 'Papelería', totalCents: 67800),
      );
      await open(tester);

      expect(find.text(r'+$12,345.00'), findsOneWidget);
      expect(find.text(r'−$678.00'), findsOneWidget);
      expect(find.text(r'+$11,600.00'), findsNothing);
      expect(find.text(r'−$580.00'), findsNothing);
    });

    testWidgets('the month switcher shows the previous month', (tester) async {
      _seedOctober(harness);
      harness.incomes.incomes.add(
        income(collectedOn: '2026-09-20', description: 'Asesoría de marca'),
      );
      await open(tester);

      await tester.tap(find.byTooltip('Mes anterior'));
      await tester.pumpAndSettle();

      expect(find.text('septiembre de 2026'), findsOneWidget);
      expect(_rowTitles(tester), ['Asesoría de marca']);
    });

    testWidgets('pages each list only when its tail is needed', (tester) async {
      harness.incomes.pageSize = 1;
      harness.expenses.pageSize = 1;
      _seedOctober(harness);
      await open(tester);
      await tester.scrollUntilVisible(
        find.text('Mantenimiento web'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();

      expect(_rowTitles(tester), [
        'Honorarios diseño web',
        'Papelería Lumen',
        'Gasolina',
        'Mantenimiento web',
      ]);
      // Two pages each, never a page past the last one.
      expect(
        harness.incomes.calls.where((c) => c.startsWith('list:2026-10')),
        hasLength(2),
      );
      expect(
        harness.expenses.calls.where((c) => c.startsWith('list:2026-10')),
        hasLength(2),
      );
    });

    testWidgets('an empty month says so and offers Capturar', (tester) async {
      await open(tester);

      expect(find.byType(CobaltoMovementRow), findsNothing);
      expect(find.text('Sin movimientos en octubre de 2026'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Capturar'), findsOneWidget);
    });

    testWidgets('a list that fails shows its error with a retry and keeps '
        'the other one', (tester) async {
      _seedOctober(harness);
      harness.incomes.failNext['list'] = const ApiUnreachable();
      await open(tester);

      expect(find.text('No se pudieron cargar los ingresos.'), findsOneWidget);
      expect(_rowTitles(tester), ['Papelería Lumen', 'Gasolina']);

      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();

      expect(find.text('No se pudieron cargar los ingresos.'), findsNothing);
      expect(_rowTitles(tester), hasLength(4));
    });

    testWidgets('both lists failing is one error with one retry', (
      tester,
    ) async {
      _seedOctober(harness);
      harness.incomes.failNext['list'] = const ApiUnreachable();
      harness.expenses.failNext['list'] = const ApiUnreachable();
      await open(tester);

      expect(find.text('Reintentar'), findsOneWidget);
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();

      expect(_rowTitles(tester), hasLength(4));
    });
  });

  group('RD-4.1 a next page that fails', () {
    /// The bottom edge of the lowest movement row on screen.
    double lastRowBottom(WidgetTester tester) =>
        tester.getRect(find.byType(CobaltoMovementRow).last).bottom;

    testWidgets('of incomes: a retry below the rows, which stay in order; '
        'the retry merges the page in', (tester) async {
      _seedOctober(harness);
      harness.incomes.incomes.add(
        income(
          id: 'i-10',
          collectedOn: '2026-10-10',
          description: 'Asesoría de marca',
        ),
      );
      harness.incomes.pageSize = 2;
      harness.incomes.failNextPage = const ApiUnreachable();
      await open(tester);

      // Page 1 of incomes (13 and 10 oct) is merged up to its tail; the
      // expense of 8 oct waits for the incomes' next page.
      expect(_rowTitles(tester), [
        'Honorarios diseño web',
        'Papelería Lumen',
        'Asesoría de marca',
      ]);
      expect(find.text('No se pudieron cargar los ingresos.'), findsOneWidget);
      final retry = find.text('Reintentar');
      expect(retry, findsOneWidget);
      expect(tester.getRect(retry).top, greaterThan(lastRowBottom(tester)));

      await tester.tap(retry);
      await tester.pumpAndSettle();

      expect(find.text('No se pudieron cargar los ingresos.'), findsNothing);
      expect(find.text('Reintentar'), findsNothing);
      expect(_rowTitles(tester), [
        'Honorarios diseño web',
        'Papelería Lumen',
        'Asesoría de marca',
        'Gasolina',
        'Mantenimiento web',
      ]);
      // The first page, the failed second, its retry.
      expect(
        harness.incomes.calls.where((c) => c.startsWith('list:2026-10')),
        hasLength(3),
      );
    });

    testWidgets('of expenses: a retry below the rows, which stay in order; '
        'the retry merges the page in', (tester) async {
      _seedOctober(harness);
      harness.expenses.expenses.add(
        expense(
          id: 'e-10',
          paidOn: '2026-10-10',
          description: 'Renta de oficina',
        ),
      );
      harness.expenses.pageSize = 2;
      harness.expenses.failNextPage = const ApiUnreachable();
      await open(tester);

      // Page 1 of expenses (13 and 10 oct) is merged up to its tail; the
      // income of 5 oct waits for the expenses' next page.
      expect(_rowTitles(tester), [
        'Honorarios diseño web',
        'Papelería Lumen',
        'Renta de oficina',
      ]);
      expect(find.text('No se pudieron cargar los gastos.'), findsOneWidget);
      final retry = find.text('Reintentar');
      expect(retry, findsOneWidget);
      expect(tester.getRect(retry).top, greaterThan(lastRowBottom(tester)));

      await tester.tap(retry);
      await tester.pumpAndSettle();

      expect(find.text('No se pudieron cargar los gastos.'), findsNothing);
      expect(find.text('Reintentar'), findsNothing);
      expect(_rowTitles(tester), [
        'Honorarios diseño web',
        'Papelería Lumen',
        'Renta de oficina',
        'Gasolina',
        'Mantenimiento web',
      ]);
      expect(
        harness.expenses.calls.where((c) => c.startsWith('list:2026-10')),
        hasLength(3),
      );
    });
  });

  group('RD-4.2 filter, summary, delete', () {
    testWidgets('the filter narrows to incomes or expenses', (tester) async {
      _seedOctober(harness);
      await open(tester);

      await tester.tap(find.text('Ingresos'));
      await tester.pumpAndSettle();
      expect(_rowTitles(tester), [
        'Honorarios diseño web',
        'Mantenimiento web',
      ]);

      await tester.tap(find.text('Gastos'));
      await tester.pumpAndSettle();
      expect(_rowTitles(tester), ['Papelería Lumen', 'Gasolina']);

      await tester.tap(find.text('Todos'));
      await tester.pumpAndSettle();
      expect(_rowTitles(tester), hasLength(4));
    });

    testWidgets('the summary counts the month from the server totals', (
      tester,
    ) async {
      // Only one page of each is loaded: the counts are the month's.
      harness.incomes.pageSize = 1;
      harness.expenses.pageSize = 1;
      _seedOctober(harness);
      await open(tester);

      expect(find.text('4 movimientos · 2 ingresos'), findsOneWidget);

      await tester.tap(find.text('Gastos'));
      await tester.pumpAndSettle();
      expect(find.text('2 gastos'), findsOneWidget);
    });

    testWidgets('with only one module on there is no filter', (tester) async {
      _seedOctober(harness);
      await open(
        tester,
        modules: {...cobaltoModules}..remove(AppModule.incomes),
      );

      expect(find.text('Todos'), findsNothing);
      expect(_rowTitles(tester), ['Papelería Lumen', 'Gasolina']);
      expect(find.text('2 gastos'), findsOneWidget);
    });

    testWidgets('the expenses legend from the server stays on top', (
      tester,
    ) async {
      _seedOctober(harness);
      await open(tester);

      expect(find.text(expenseLegend), findsOneWidget);
    });

    testWidgets('swiping a row deletes it at once and offers Undo', (
      tester,
    ) async {
      _seedOctober(harness);
      await open(tester);

      await tester.drag(find.text('Gasolina'), const Offset(-600, 0));
      await tester.pumpAndSettle();

      expect(find.text('Gasolina'), findsNothing);
      expect(harness.expenses.deleted, contains('e-08'));
      expect(find.text('3 movimientos · 2 ingresos'), findsOneWidget);

      await tester.tap(find.text('Deshacer'));
      await tester.pumpAndSettle();

      expect(harness.expenses.deleted, isNot(contains('e-08')));
      expect(find.text('Gasolina'), findsOneWidget);
    });

    testWidgets('a screen reader deletes an income with the named action', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      _seedOctober(harness);
      await open(tester);

      final row = find.ancestor(
        of: find.text('Mantenimiento web'),
        matching: find.byType(CobaltoMovementRow),
      );
      final node = tester.getSemantics(row);
      final action = node.getSemanticsData().customSemanticsActionIds!.single;
      expect(
        CustomSemanticsAction.getAction(action)!.label,
        'Eliminar ingreso: Mantenimiento web',
      );
      node.owner!.performAction(node.id, SemanticsAction.customAction, action);
      await tester.pumpAndSettle();

      expect(harness.incomes.deleted, contains('i-05'));
      expect(find.text('Mantenimiento web'), findsNothing);
      semantics.dispose();
    });

    testWidgets('a refused delete brings the row back and says so', (
      tester,
    ) async {
      _seedOctober(harness);
      harness.expenses.failNext['delete'] = const ApiUnreachable();
      await open(tester);

      await tester.drag(find.text('Gasolina'), const Offset(-600, 0));
      await tester.pumpAndSettle();

      expect(find.text('Gasolina'), findsOneWidget);
      expect(find.text('No se pudo eliminar el gasto.'), findsOneWidget);
    });
  });

  group('RD-4.3 rows open their record', () {
    testWidgets('an income opens its edit screen over the shell; back '
        'returns to the list', (tester) async {
      _seedOctober(harness);
      await open(tester);

      await tester.tap(find.text('Mantenimiento web'));
      await tester.pumpAndSettle();

      expect(find.byType(IncomeEditScreen), findsOneWidget);
      expect(harness.location, '/ingresos/i-05/editar');

      await harness.pressBack(tester);
      expect(find.byType(MovementsScreen), findsOneWidget);
    });

    testWidgets('an expense opens its detail (RD-5.3)', (tester) async {
      _seedOctober(harness);
      await open(tester);

      await tester.tap(find.text('Gasolina'));
      await tester.pumpAndSettle();

      expect(find.byType(ExpenseDetailScreen), findsOneWidget);
      expect(harness.location, '/gastos/e-08');
    });

    testWidgets('each row reads as one phrase with the amount in words', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      _seedOctober(harness);
      await open(tester);

      final row = find.ancestor(
        of: find.text('Gasolina'),
        matching: find.byType(CobaltoMovementRow),
      );
      expect(
        tester.getSemantics(row).label,
        'Gasto. Gasolina. Software y suscripciones. Menos 1,102 pesos',
      );
      semantics.dispose();
    });

    testWidgets('every target of the tab is at least 48×48', (tester) async {
      _seedOctober(harness);
      await open(tester);

      // The bottom navigation is the shell's (RD-2), not the tab's.
      final targets = find.descendant(
        of: find.byType(MovementsScreen),
        matching: find.byWidgetPredicate(
          (w) => w is InkWell || w is IconButton,
        ),
      );
      expect(targets, findsWidgets);
      for (final target in targets.evaluate()) {
        final widget = find.byWidget(target.widget);
        // An IconButton's own ink is smaller; its 48 px box is the target.
        final inIconButton = find.ancestor(
          of: widget,
          matching: find.byType(IconButton),
        );
        if (target.widget is InkWell && inIconButton.evaluate().isNotEmpty) {
          continue;
        }
        final size = tester.getSize(widget);
        expect(size.height, greaterThanOrEqualTo(48), reason: '$target');
        expect(size.width, greaterThanOrEqualTo(48), reason: '$target');
      }
    });

    testWidgets('nothing overflows at text ×1.3 and ×2', (tester) async {
      _seedOctober(harness);
      for (final scale in [1.3, 2.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await open(tester);

        expect(tester.takeException(), isNull, reason: '×$scale');
        expect(find.text('Honorarios diseño web'), findsOneWidget);
      }
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
  });
}
