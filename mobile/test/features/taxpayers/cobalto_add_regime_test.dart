import 'package:control_contable/api/generated/models/taxpayer.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/widgets/cobalto/page_header.dart';
import 'package:control_contable/features/taxpayers/taxpayers_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/cobalto_a11y.dart';
import 'pump_onboarding.dart';
import 'taxpayers_fakes.dart';

final Taxpayer _ana = taxpayer(
  regimes: [
    heldRegime('612', options: {'iva_fully_taxable': true}),
  ],
);

const String _title = 'Nuevo régimen';

/// Ajustes › Contribuyentes › "Agregar régimen" (RD-11.1, RD-10 code
/// review MINOR 1): one look per flag, never the old app bar over the
/// Cobalto step header and regimes card.
void main() {
  late OnboardingHarness harness;

  setUp(() => harness = OnboardingHarness());

  Future<void> open(WidgetTester tester, {bool redesign = true}) async {
    await harness.pump(
      tester,
      location: TaxpayersRoutes.settings(_ana.id),
      taxpayers: [_ana],
      alsoEnabled: {if (redesign) AppModule.redesignCobalto},
    );
    await tapText(tester, 'Agregar régimen');
  }

  testWidgets('flag ON: the Cobalto page header with its back control, '
      'no app bar', (tester) async {
    await open(tester);

    expect(harness.location, TaxpayersRoutes.addRegime(_ana.id));
    expect(find.byType(AppBar), findsNothing);
    expect(find.widgetWithText(CobaltoPageHeader, _title), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Regresar'));
    await tester.pumpAndSettle();
    expect(harness.location, TaxpayersRoutes.settings(_ana.id));
  });

  testWidgets('flag ON: the title is a heading', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);

    expect(
      tester.getSemantics(find.text(_title)),
      matchesSemantics(label: _title, isHeader: true),
    );
    semantics.dispose();
  });

  testWidgets('flag OFF: the old screen under its app bar, unchanged', (
    tester,
  ) async {
    await open(tester, redesign: false);

    expect(find.widgetWithText(AppBar, _title), findsOneWidget);
    expect(find.byType(CobaltoPageHeader), findsNothing);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(harness.location, TaxpayersRoutes.settings(_ana.id));
  });

  cobaltoA11ySweep('Nuevo régimen', (tester, _) => open(tester));
}
