import 'package:control_contable/api/generated/models/field_error.dart';
import 'package:control_contable/api/generated/models/tax_input_value.dart';
import 'package:control_contable/api/generated/models/tax_inputs.dart';
import 'package:control_contable/core/access/read_only_access.dart';
import 'package:control_contable/core/forms/app_text_field.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/features/tax_engine/tax_engine_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'estimate_fixtures.dart';
import 'pump_estimate.dart';
import 'tax_inputs_fixtures.dart';

const String _priorPayments = 'prior_provisional_payments';

String _inputs(String regime, {String? field}) => TaxEngineRoutes.taxInputs(
  fixtureTaxpayerId,
  regime,
  fiscalYear: 2026,
  field: field ?? _priorPayments,
);

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is AppTextField && widget.field.label == label,
);

String _textOf(WidgetTester tester, String label) =>
    tester.widget<AppTextField>(_field(label)).field.text.text;

Future<void> _type(WidgetTester tester, String label, String text) async {
  final field = find.descendant(
    of: _field(label),
    matching: find.byType(TextField),
  );
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.tap(field);
  await tester.enterText(field, text);
  await tester.pump();
}

Future<void> _blur(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}

Future<void> _tapSave(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, 'Guardar y recalcular'));
  await tester.pump();
}

/// Opens the estimate, then the inputs form at [location] on top of it,
/// in the Cobalto look unless [redesign] is off.
Future<void> _open(
  EstimateHarness harness,
  WidgetTester tester, {
  String? location,
  TaxInputs? inputs,
  bool redesign = true,
}) async {
  if (inputs != null) harness.repository.inputsFallback = inputs;
  await harness.pump(tester, redesign: redesign);
  await harness.push(tester, location ?? _inputs('612'));
}

TaxInputs _inputs601() =>
    taxInputsFrom(taxInputsJson(regime: '601', definitions: defs601));

void main() {
  late EstimateHarness harness;

  setUp(() => harness = EstimateHarness());

  group('DatosDelMes (RD-7.2), flag ON', () {
    testWidgets('the Cobalto header, the intro and the card of fields', (
      tester,
    ) async {
      await _open(harness, tester);

      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Tus datos fiscales'), findsOneWidget);
      expect(find.text('Régimen 612 · Ejercicio 2026'), findsOneWidget);
      expect(
        find.text('Datos que necesita tu estimado', skipOffstage: false),
        findsOneWidget,
      );
      expect(find.textContaining('se calcula con cero'), findsOneWidget);
      expect(_textOf(tester, 'Pago de enero'), '2,000.00');
    });

    testWidgets('saves every value, then goes back to a refreshed '
        'estimate', (tester) async {
      await _open(harness, tester);
      final estimateReads = harness.repository.calls.length;

      await _type(tester, 'Pago de febrero', '1,500');
      await _tapSave(tester);
      await tester.pumpAndSettle();

      expect(
        harness.repository.saves.single.values,
        contains(
          const TaxInputValue(
            key: _priorPayments,
            month: 2,
            valueCents: 150000,
          ),
        ),
      );
      expect(harness.location, TaxEngineRoutes.estimate);
      expect(harness.repository.calls.length, greaterThan(estimateReads));
      expect(find.textContaining('Guardamos tus datos'), findsOneWidget);
    });

    testWidgets('an amount that is not es-MX money is refused on blur', (
      tester,
    ) async {
      await _open(harness, tester);

      await _type(tester, 'PTU pagada en el ejercicio', '1.234,50');
      await _blur(tester);

      expect(
        find.text('Escribe un monto, por ejemplo 1,234.50.'),
        findsOneWidget,
      );
    });

    testWidgets("the server's verdict lands on the field it names", (
      tester,
    ) async {
      harness.repository.saveReplies.add(
        const ApiValidationFailure([
          FieldError(
            field: 'values.0.value_rate',
            code: 'out_of_range',
            message: 'x',
          ),
        ]),
      );
      await _open(
        harness,
        tester,
        location: _inputs('601', field: 'coeficiente_utilidad'),
        inputs: _inputs601(),
      );

      await _type(tester, 'Coeficiente de utilidad', '0.5');
      await _tapSave(tester);
      await tester.pumpAndSettle();

      expect(find.text('Revisa 1 dato antes de guardar'), findsOneWidget);
      expect(harness.location, contains('/datos/601'));
    });

    testWidgets('a read-only account sees its values; saving shows the '
        'paywall and keeps them', (tester) async {
      harness.repository.saveReplies.add(const ApiEntitlementRequired());
      await _open(harness, tester);

      await _type(tester, 'Pago de febrero', '500');
      await _tapSave(tester);
      await tester.pumpAndSettle();

      expect(find.text('Tu cuenta es de solo consulta'), findsOneWidget);
      expect(harness.container.read(readOnlyAccessProvider), isTrue);
      await tester.tap(find.text('Entendido'));
      await tester.pumpAndSettle();
      expect(harness.location, _inputs('612'));
      expect(_textOf(tester, 'Pago de febrero'), '500.00');
    });

    testWidgets('a failed load keeps the header and offers a retry', (
      tester,
    ) async {
      harness.repository.inputsReplies.add(const ApiUnreachable());
      await _open(harness, tester);

      expect(find.text('Tus datos fiscales'), findsOneWidget);
      expect(find.textContaining('No hay conexión'), findsOneWidget);
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();

      expect(_field('Pago de enero'), findsOneWidget);
    });

    testWidgets('leaving with changes asks first', (tester) async {
      await _open(harness, tester);
      await _type(tester, 'PTU pagada en el ejercicio', '100');

      await tester.tap(find.bySemanticsLabel('Regresar'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(harness.location, _inputs('612'));
    });

    testWidgets('a11y: heading and guidelines', (tester) async {
      final semantics = tester.ensureSemantics();
      await _open(harness, tester);

      expect(
        tester.getSemantics(find.text('Tus datos fiscales')),
        matchesSemantics(label: 'Tus datos fiscales', isHeader: true),
      );
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      semantics.dispose();
    });
  });

  testWidgets('flag OFF: the old form, unchanged', (tester) async {
    await _open(harness, tester, redesign: false);

    expect(find.text('Datos fiscales'), findsOneWidget);
    expect(find.text('Tus datos fiscales'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Guardar'), findsOneWidget);
  });
}
