import 'package:control_contable/features/annual/annual_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/choice_finders.dart';
import '../tax_engine/estimate_fixtures.dart' show fixtureTaxpayerId;
import '../taxpayers/pump_onboarding.dart' show inputLabeled, typeInto;
import 'annual_inputs_fixtures.dart';
import 'pump_annual_inputs.dart';

final String _payments = AnnualRoutes.filedPayments(
  fixtureTaxpayerId,
  2026,
  '612',
);
final String _deductions = AnnualRoutes.personalDeductions(
  fixtureTaxpayerId,
  2026,
);
final String _newDeduction = AnnualRoutes.newPersonalDeduction(
  fixtureTaxpayerId,
  2026,
);
final String _salary = AnnualRoutes.salaryStatements(fixtureTaxpayerId, 2026);

Future<void> _guidelines(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(textContrastGuideline));
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
}

void _expectHeader(WidgetTester tester, String title) {
  expect(find.byType(AppBar), findsNothing);
  expect(
    tester.getSemantics(find.text(title)),
    matchesSemantics(label: title, isHeader: true),
  );
  expect(find.bySemanticsLabel('Regresar'), findsOneWidget);
}

/// RD-8.3: the annual input screens in the Cobalto look (manual only, the
/// behavior of ANN-19..21 unchanged).
void main() {
  late AnnualInputsHarness harness;

  setUp(() => harness = AnnualInputsHarness());

  group('PagosPresentados, flag ON', () {
    testWidgets('the Cobalto header over the same twelve rows', (tester) async {
      final semantics = tester.ensureSemantics();
      await harness.pump(tester, location: _payments, redesign: true);

      _expectHeader(tester, 'Pagos presentados');
      expect(find.text('ISR mensual 2026 · régimen 612'), findsOneWidget);
      expect(inputLabeled('Enero'), findsOneWidget);
      await _guidelines(tester);
      semantics.dispose();
    });

    testWidgets("the year total is the server's, even when the months "
        "don't add up", (tester) async {
      harness.inputs.payments['612'] = filedPaymentsOf().copyWith(
        totalEffectiveCents: 4860000,
      );
      await harness.pump(tester, location: _payments, redesign: true);

      expect(find.text(r'Total del año: $48,600.00'), findsOneWidget);
      expect(find.text(r'Total del año: $12,000.00'), findsNothing);
    });

    testWidgets('back with changes asks first', (tester) async {
      await harness.pump(tester, location: _payments, redesign: true);
      await tester.enterText(inputLabeled('Marzo'), '1,500');
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('Regresar'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(harness.location, _payments);
    });
  });

  group('DeduccionesPersonales and NuevaDeduccion, flag ON', () {
    testWidgets('the Cobalto header and the add action at the bottom', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      harness.inputs.deductions.add(deductionJson());
      await harness.pump(tester, location: _deductions, redesign: true);

      _expectHeader(tester, 'Deducciones personales');
      expect(find.text('2026 · bajan tu ISR anual'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(
        find.widgetWithText(FilledButton, 'Agregar deducción'),
        findsOneWidget,
      );
      await _guidelines(tester);
      semantics.dispose();
    });

    testWidgets('add opens the Cobalto form: a card of fields and "Guardar '
        'deducción"', (tester) async {
      final semantics = tester.ensureSemantics();
      await harness.pump(tester, location: _deductions, redesign: true);

      await tester.tap(find.widgetWithText(FilledButton, 'Agregar deducción'));
      await tester.pumpAndSettle();

      expect(harness.location, _newDeduction);
      _expectHeader(tester, 'Nueva deducción');
      expect(find.text('Datos de la deducción'), findsOneWidget);
      expect(find.text('Tipo de deducción'), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Guardar deducción'),
        findsOneWidget,
      );
      await _guidelines(tester);
      semantics.dispose();
    });

    Future<void> openDirtyForm(WidgetTester tester) async {
      await harness.pump(tester, location: _deductions, redesign: true);
      await tester.tap(find.widgetWithText(FilledButton, 'Agregar deducción'));
      await tester.pumpAndSettle();
      await chooseIn(
        tester,
        'Tipo de deducción',
        'Honorarios médicos y hospitalarios',
      );
      await typeInto(tester, 'Monto', '500');
    }

    String typedAmount(WidgetTester tester) =>
        tester.widget<TextField>(inputLabeled('Monto')).controller!.text;

    for (final (way, leave) in [
      (
        'Regresar',
        (WidgetTester tester) async {
          await tester.tap(find.bySemanticsLabel('Regresar'));
          await tester.pumpAndSettle();
        },
      ),
      (
        'the system back',
        (WidgetTester tester) async {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        },
      ),
    ]) {
      testWidgets('with changes, $way asks first; "Seguir editando" keeps '
          'the typing', (tester) async {
        await openDirtyForm(tester);

        await leave(tester);

        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(find.text('Seguir editando'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(harness.location, _newDeduction);
        expect(typedAmount(tester), contains('500'));
      });

      testWidgets('with changes, $way then "Descartar" leaves to the list', (
        tester,
      ) async {
        await openDirtyForm(tester);

        await leave(tester);
        await tester.tap(find.text('Descartar'));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(harness.location, _deductions);
        expect(harness.inputs.deductions, isEmpty);
      });
    }

    testWidgets('the form leaves at once when untouched', (tester) async {
      await harness.pump(tester, location: _newDeduction, redesign: true);

      await tester.tap(find.bySemanticsLabel('Regresar'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(harness.location, isNot(_newDeduction));
    });
  });

  group('ConstanciasSueldo, flag ON', () {
    testWidgets('the Cobalto header, "Tus constancias" and the add action', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      harness.inputs.statements.add(statementJson());
      await harness.pump(tester, location: _salary, redesign: true);

      _expectHeader(tester, 'Constancias de sueldos');
      expect(find.text('2026 · si también recibiste sueldo'), findsOneWidget);
      expect(find.text('Tus constancias'), findsOneWidget);
      expect(find.text('Empresa A'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
      await _guidelines(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'Agregar constancia'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('salary-statement-sheet')),
        findsOneWidget,
      );
      semantics.dispose();
    });
  });

  group('ConstanciasSueldo sheet with changes, flag ON', () {
    final sheet = find.byKey(const ValueKey('salary-statement-sheet'));
    final income = find.descendant(of: sheet, matching: find.byType(TextField));

    Future<void> openDirtySheet(WidgetTester tester) async {
      await harness.pump(tester, location: _salary, redesign: true);
      await tester.tap(find.widgetWithText(FilledButton, 'Agregar constancia'));
      await tester.pumpAndSettle();
      await tester.enterText(income.first, '450,000');
      await tester.pumpAndSettle();
    }

    for (final (way, leave) in [
      (
        'Cancelar',
        (WidgetTester tester) async {
          final cancel = find.descendant(
            of: sheet,
            matching: find.widgetWithText(TextButton, 'Cancelar'),
          );
          await tester.ensureVisible(cancel);
          await tester.pumpAndSettle();
          await tester.tap(cancel);
          await tester.pumpAndSettle();
        },
      ),
      (
        'the system back',
        (WidgetTester tester) async {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        },
      ),
    ]) {
      testWidgets('$way asks first; "Seguir editando" keeps the sheet and '
          'the typing', (tester) async {
        await openDirtySheet(tester);

        await leave(tester);

        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(find.text('Seguir editando'));
        await tester.pumpAndSettle();
        expect(sheet, findsOneWidget);
        expect(
          tester.widget<TextField>(income.first).controller!.text,
          contains('450'),
        );
        expect(harness.location, _salary);
      });

      testWidgets('$way then "Descartar" closes the sheet only', (
        tester,
      ) async {
        await openDirtySheet(tester);

        await leave(tester);
        await tester.tap(find.text('Descartar'));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(sheet, findsNothing);
        expect(harness.location, _salary);
        expect(harness.inputs.createdStatements, isEmpty);
      });
    }
  });

  group('flag OFF: the old screens, unchanged', () {
    // Beyond the title, each screen keeps a widget only the old look has.
    for (final (location, title, legacy) in [
      (
        _payments,
        'Pagos provisionales presentados',
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Régimen 612'),
        ),
      ),
      (
        _deductions,
        'Deducciones personales',
        find.widgetWithText(FloatingActionButton, 'Agregar deducción'),
      ),
      (
        _newDeduction,
        'Nueva deducción',
        find.widgetWithText(TextButton, 'Cancelar'),
      ),
      (
        _salary,
        'Constancias de sueldos',
        find.widgetWithText(FloatingActionButton, 'Agregar constancia'),
      ),
    ]) {
      testWidgets(title, (tester) async {
        await harness.pump(tester, location: location);

        expect(find.widgetWithText(AppBar, title), findsOneWidget);
        expect(find.bySemanticsLabel('Regresar'), findsNothing);
        expect(legacy, findsOneWidget);
      });
    }
  });
}
