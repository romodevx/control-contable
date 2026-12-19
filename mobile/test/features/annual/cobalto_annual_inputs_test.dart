import 'package:control_contable/features/annual/annual_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tax_engine/estimate_fixtures.dart' show fixtureTaxpayerId;
import '../taxpayers/pump_onboarding.dart' show inputLabeled;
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

  group('flag OFF: the old screens, unchanged', () {
    for (final (location, title) in [
      (_payments, 'Pagos provisionales presentados'),
      (_deductions, 'Deducciones personales'),
      (_newDeduction, 'Nueva deducción'),
      (_salary, 'Constancias de sueldos'),
    ]) {
      testWidgets(title, (tester) async {
        await harness.pump(tester, location: location);

        expect(find.widgetWithText(AppBar, title), findsOneWidget);
        expect(find.bySemanticsLabel('Regresar'), findsNothing);
      });
    }
  });
}
