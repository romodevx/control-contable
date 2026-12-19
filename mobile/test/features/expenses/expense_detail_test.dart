import 'dart:async';

import 'package:control_contable/api/generated/models/expense.dart';
import 'package:control_contable/core/access/read_only_access.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/router/app_router.dart';
import 'package:control_contable/core/widgets/cobalto/hero_card.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/expenses/expenses_routes.dart';
import 'package:control_contable/features/expenses/presentation/cobalto/expense_detail_screen.dart';
import 'package:control_contable/features/expenses/presentation/expense_edit_screen.dart';
import 'package:control_contable/features/home/home_routes.dart';
import 'package:control_contable/features/movements/presentation/movements_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../home/pump_shell.dart';
import '../taxpayers/pump_onboarding.dart' show tapText, typeInto;
import 'expenses_fakes.dart';
import 'pump_expenses.dart';

const _id = 'e-08';

/// The server's total, one centavo off the subtotal plus IVA on purpose:
/// the screen shows it as sent, never a sum of its own.
const int _serverTotal = 110201;

void _seed(List<Expense> into, {bool deductible = true}) => into.add(
  expense(
    id: _id,
    paidOn: '2026-10-08',
    description: 'Gasolina',
    amountCents: 95000,
    ivaCents: 15200,
    totalCents: _serverTotal,
    deductible: deductible,
  ),
);

void main() {
  group('RD-5.3 from Movimientos (flag ON)', () {
    late ShellHarness harness;

    setUp(() => harness = ShellHarness());

    Future<void> openDetail(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(390, 1400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      _seed(harness.expenses.expenses);
      await harness.pump(tester, location: CobaltoTabRoutes.movements);
      await tester.tap(find.text('Gasolina'));
      await tester.pumpAndSettle();
    }

    testWidgets('an expense row opens its detail over the shell', (
      tester,
    ) async {
      await openDetail(tester);

      expect(find.byType(ExpenseDetailScreen), findsOneWidget);
      expect(harness.location, ExpensesRoutes.detailOf(_id));

      await harness.pressBack(tester);
      expect(find.byType(MovementsScreen), findsOneWidget);
    });

    testWidgets("the server's total and each part on its own line, never "
        'summed here', (tester) async {
      await openDetail(tester);

      // The hero and the Total line, both the server's total_cents.
      expect(
        find.descendant(
          of: find.byKey(CobaltoHeroCard.amountKey),
          matching: find.text(r'$1,102.01'),
        ),
        findsOneWidget,
      );
      expect(find.text(r'$1,102.01'), findsNWidgets(2));
      expect(find.text(r'$950.00'), findsOneWidget);
      expect(find.text(r'$152.00'), findsOneWidget);
      expect(find.text('IVA 16 %'), findsOneWidget);
      expect(find.text(r'$1,102.00'), findsNothing);
      expect(find.text('Subtotal'), findsWidgets);
      expect(find.text('Retención de ISR'), findsNothing);
    });

    testWidgets('the mandatory legend and the deductible verdict show', (
      tester,
    ) async {
      await openDetail(tester);

      expect(find.byType(EstimateLegend), findsOneWidget);
      expect(find.text(expenseLegend), findsOneWidget);
      expect(find.text('Deducible'), findsOneWidget);
    });

    testWidgets('Editar opens the edit page; back on the detail it shows '
        'the stored expense again', (tester) async {
      await openDetail(tester);

      await tapText(tester, 'Editar');
      expect(find.byType(ExpenseEditScreen), findsOneWidget);
      expect(harness.location, ExpensesRoutes.editOf(_id));

      await typeInto(tester, 'Monto sin IVA', '600');
      await tapText(tester, 'Guardar');

      expect(find.byType(ExpenseDetailScreen), findsOneWidget);
      expect(find.text(r'$600.00'), findsWidgets);
    });

    testWidgets('Eliminar deletes at once, returns and offers Undo', (
      tester,
    ) async {
      await openDetail(tester);

      await tapText(tester, 'Eliminar');

      expect(harness.expenses.deleted, [_id]);
      expect(find.byType(ExpenseDetailScreen), findsNothing);
      expect(find.byType(MovementsScreen), findsOneWidget);
      expect(find.text('Gasto eliminado'), findsOneWidget);

      await tester.tap(find.text('Deshacer'));
      await tester.pumpAndSettle();

      expect(harness.expenses.calls, contains('restore:$_id'));
      expect(harness.expenses.deleted, isEmpty);
    });

    testWidgets('a read-only account can still delete (restores never '
        'answer 402)', (tester) async {
      await openDetail(tester);
      harness.container.read(readOnlyAccessProvider.notifier).markReadOnly();
      await tester.pumpAndSettle();

      await tapText(tester, 'Eliminar');

      expect(harness.expenses.deleted, [_id]);
      expect(find.text('Gasto eliminado'), findsOneWidget);
    });

    testWidgets('a named back button, the amount read as one phrase, '
        'headings', (tester) async {
      final semantics = tester.ensureSemantics();
      await openDetail(tester);

      final back = find.bySemanticsLabel('Regresar');
      expect(
        tester.getSize(find.byType(IconButton).first).shortestSide,
        greaterThanOrEqualTo(44),
      );
      expect(
        tester.getSemantics(back),
        isSemantics(isButton: true, hasTapAction: true),
      );
      expect(find.bySemanticsLabel(RegExp('^Pagaste: ')), findsOneWidget);
      expect(
        tester.getSemantics(find.text('Gasto').first),
        isSemantics(isHeader: true),
      );
      expect(
        tester.getSemantics(find.text('¿Es deducible?')),
        isSemantics(isHeader: true),
      );
      semantics.dispose();
    });
  });

  group('RD-5.3 deep links', () {
    late ExpensesHarness harness;

    setUp(() => harness = ExpensesHarness());

    testWidgets('flag ON: the detail loads the expense from the server', (
      tester,
    ) async {
      _seed(harness.expenses.expenses, deductible: false);
      await harness.pump(
        tester,
        taxpayer: anaOneRegime,
        extraModules: {AppModule.redesignCobalto},
        location: null,
      );
      unawaited(
        harness.container
            .read(appRouterProvider)
            .push<void>(ExpensesRoutes.detailOf(_id)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ExpenseDetailScreen), findsOneWidget);
      expect(harness.expenses.calls, contains('get:$_id'));
      expect(find.text('No deducible'), findsOneWidget);
    });

    testWidgets('flag ON: back on a deep link lands on the expenses list', (
      tester,
    ) async {
      _seed(harness.expenses.expenses, deductible: false);
      await harness.pump(
        tester,
        taxpayer: anaOneRegime,
        extraModules: {AppModule.redesignCobalto},
        location: null,
      );
      final router = harness.container.read(appRouterProvider);
      router.go(ExpensesRoutes.detailOf(_id));
      await tester.pumpAndSettle();
      expect(find.byType(ExpenseDetailScreen), findsOneWidget);

      await tester.tap(
        find.bySemanticsLabel(RegExp('Regresar|Atrás|Volver')).first,
      );
      await tester.pumpAndSettle();

      expect(find.byType(ExpenseDetailScreen), findsNothing);
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        ExpensesRoutes.list,
      );
    });

    testWidgets('flag ON: withheld amounts show as their own lines', (
      tester,
    ) async {
      harness.expenses.expenses.add(
        expense(
          id: _id,
          amountCents: 1000000,
          ivaCents: 160000,
          isrWithheldCents: 100000,
          ivaWithheldCents: 106667,
          totalCents: 953333,
        ),
      );
      await harness.pump(
        tester,
        taxpayer: moral601,
        extraModules: {AppModule.redesignCobalto},
        location: null,
      );
      unawaited(
        harness.container
            .read(appRouterProvider)
            .push<void>(ExpensesRoutes.detailOf(_id)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Retención de ISR'), findsOneWidget);
      expect(find.text(r'$1,000.00'), findsWidgets);
      expect(find.text('Retención de IVA'), findsOneWidget);
      expect(find.text(r'$1,066.67'), findsWidgets);
      expect(find.text(r'$9,533.33'), findsNWidgets(2));
    });

    testWidgets('flag OFF: the same location opens the edit page', (
      tester,
    ) async {
      _seed(harness.expenses.expenses);
      await harness.pump(tester, taxpayer: anaOneRegime, location: null);
      unawaited(
        harness.container
            .read(appRouterProvider)
            .push<void>(ExpensesRoutes.detailOf(_id)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ExpenseDetailScreen), findsNothing);
      expect(find.byType(ExpenseEditScreen), findsOneWidget);
    });
  });
}
