import 'package:control_contable/api/generated/models/taxpayer.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/features/taxpayers/taxpayers_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pump_onboarding.dart';
import 'taxpayers_fakes.dart';

final Taxpayer _ana = taxpayer(
  regimes: [
    heldRegime('612', options: {'iva_fully_taxable': true}),
  ],
);

const String _optionLabel = 'Todo lo que cobro causa IVA';

void main() {
  late OnboardingHarness harness;

  setUp(() => harness = OnboardingHarness());

  Future<void> open(WidgetTester tester, {bool redesign = true}) =>
      harness.pump(
        tester,
        location: TaxpayersRoutes.regimeOptions(_ana.id, '612'),
        taxpayers: [_ana],
        alsoEnabled: {if (redesign) AppModule.redesignCobalto},
      );

  group('OpcionesRegimen (RD-7.2), flag ON', () {
    testWidgets('the Cobalto header, the regime, the options card and the '
        'warning under it', (tester) async {
      await open(tester);

      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Opciones del régimen'), findsOneWidget);
      expect(find.bySemanticsLabel('Regresar'), findsOneWidget);
      expect(
        find.text('612 · Actividades empresariales y profesionales'),
        findsOneWidget,
      );
      expect(find.text('Opciones'), findsOneWidget);
      expect(find.text(_optionLabel), findsOneWidget);
      final warning = find.textContaining(
        'aplica a todos los meses de este régimen',
      );
      expect(warning, findsOneWidget);
      expect(
        tester.getTopLeft(warning).dy,
        greaterThan(tester.getBottomLeft(find.text(_optionLabel)).dy),
      );
    });

    testWidgets('saves the options and goes back', (tester) async {
      await open(tester);

      await tapText(tester, _optionLabel);
      await tapText(tester, 'Guardar');

      expect(
        harness.repository.calls,
        contains('updateOptions:612 {iva_fully_taxable: false}'),
      );
      expect(
        harness.location,
        isNot(TaxpayersRoutes.regimeOptions(_ana.id, '612')),
      );
      expect(find.text('Guardamos las opciones.'), findsOneWidget);
    });

    testWidgets('a rejected option stops the save and is summed up', (
      tester,
    ) async {
      harness.repository.failNext['updateOptions'] = ApiValidationFailure([
        detail('options.iva_fully_taxable', 'invalid_option'),
      ]);
      await open(tester);

      await tapText(tester, 'Guardar');

      expect(find.text('Revisa 1 dato antes de guardar'), findsOneWidget);
      expect(harness.location, TaxpayersRoutes.regimeOptions(_ana.id, '612'));
    });

    testWidgets('a read-only user sees the paywall', (tester) async {
      harness.repository.failNext['updateOptions'] =
          const ApiEntitlementRequired();
      await open(tester);

      await tapText(tester, 'Guardar');

      expect(find.text('Tu cuenta es de solo consulta'), findsOneWidget);
    });

    testWidgets('a failed catalog keeps the header and offers a retry', (
      tester,
    ) async {
      harness.repository.catalogFailure = const ApiUnreachable();
      await open(tester);

      expect(find.text('Opciones del régimen'), findsOneWidget);
      expect(find.text('No se pudieron cargar los regímenes.'), findsOneWidget);
      await tapText(tester, 'Reintentar');

      expect(find.text(_optionLabel), findsOneWidget);
    });

    testWidgets('a11y: heading and guidelines', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester);

      expect(
        tester.getSemantics(find.text('Opciones del régimen')),
        matchesSemantics(label: 'Opciones del régimen', isHeader: true),
      );
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      semantics.dispose();
    });
  });

  testWidgets('flag OFF: the old screen, unchanged', (tester) async {
    await open(tester, redesign: false);

    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('Opciones'), findsNothing);
    expect(
      find.text('Con estas opciones calculamos bien tus impuestos.'),
      findsNothing,
    );
  });
}
