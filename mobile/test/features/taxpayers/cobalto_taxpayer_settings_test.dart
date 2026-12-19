import 'package:control_contable/api/generated/models/taxpayer.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/features/taxpayers/presentation/settings/taxpayer_settings_screen.dart';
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
final Taxpayer _lumen = taxpayer(
  id: secondTaxpayerId,
  displayName: 'Estudio Lumen',
  regimes: [heldRegime('626')],
);

const _title = 'Contribuyentes';
const _nameLabel = 'Nombre para identificarlo';
const _discardTitle = '¿Descartar los cambios?';

void main() {
  late OnboardingHarness harness;

  setUp(() => harness = OnboardingHarness());

  Future<void> open(
    WidgetTester tester, {
    bool redesign = true,
    List<Taxpayer>? taxpayers,
    Brightness brightness = Brightness.light,
  }) => harness.pump(
    tester,
    location: TaxpayersRoutes.settings(_ana.id),
    taxpayers: taxpayers ?? [_ana, _lumen],
    brightness: brightness,
    alsoEnabled: {if (redesign) AppModule.redesignCobalto},
  );

  Future<void> tapBack(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('Regresar'));
    await tester.pumpAndSettle();
  }

  Future<void> typeUnsavedName(WidgetTester tester) async {
    await tapText(tester, 'Editar nombre');
    await typeInto(tester, _nameLabel, 'Ana G');
  }

  group('Contribuyentes (RD-9.3), flag ON', () {
    testWidgets('a Cobalto header, one tab per taxpayer and the three cards', (
      tester,
    ) async {
      await open(tester);

      expect(find.byType(AppBar), findsNothing);
      expect(find.text(_title), findsOneWidget);
      expect(find.bySemanticsLabel('Regresar'), findsOneWidget);
      expect(find.text('Estudio Lumen'), findsOneWidget, reason: 'its tab');
      expect(find.text('Datos'), findsOneWidget);
      expect(find.text('Regímenes'), findsOneWidget);
      expect(find.text('Archivar o eliminar'), findsOneWidget);
      expect(find.text('612 · Régimen 612'), findsOneWidget);
      expect(find.text('Editar nombre'), findsOneWidget);
      expect(find.text('Corregir RFC'), findsOneWidget);
      // The giro is the legal-grounding epic's (§7).
      expect(find.text('Actividad'), findsNothing);
    });

    testWidgets('a single taxpayer has no tabs', (tester) async {
      await open(tester, taxpayers: [_ana]);

      expect(find.bySemanticsLabel('Elige contribuyente'), findsNothing);
    });

    testWidgets('a tab shows the other taxpayer', (tester) async {
      await open(tester);

      await tapText(tester, 'Estudio Lumen');

      expect(find.text('626 · Régimen 626'), findsOneWidget);
      expect(find.text('612 · Régimen 612'), findsNothing);
    });

    testWidgets('rename still saves in place', (tester) async {
      await open(tester);
      await typeUnsavedName(tester);

      await tapText(tester, 'Guardar');

      expect(harness.repository.calls, contains('rename:Ana G'));
    });

    testWidgets('back with nothing typed leaves at once', (tester) async {
      await open(tester);

      await tapBack(tester);

      expect(find.byType(TaxpayerSettingsScreen), findsNothing);
    });

    testWidgets('header back with an unsaved name asks; keep stays', (
      tester,
    ) async {
      await open(tester);
      await typeUnsavedName(tester);

      await tapBack(tester);
      expect(find.text(_discardTitle), findsOneWidget);
      await tapText(tester, 'Seguir editando');

      expect(find.byType(TaxpayerSettingsScreen), findsOneWidget);
      expect(find.text('Ana G'), findsOneWidget);
    });

    testWidgets('system back with an unsaved name asks; discard leaves', (
      tester,
    ) async {
      await open(tester);
      await typeUnsavedName(tester);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(_discardTitle), findsOneWidget);
      await tapText(tester, 'Descartar');

      expect(find.byType(TaxpayerSettingsScreen), findsNothing);
      expect(
        harness.repository.calls.where((c) => c.startsWith('rename')),
        isEmpty,
      );
    });

    testWidgets('switching tab with an unsaved name asks first', (
      tester,
    ) async {
      await open(tester);
      await typeUnsavedName(tester);

      await tapText(tester, 'Estudio Lumen');
      expect(find.text(_discardTitle), findsOneWidget);
      await tapText(tester, 'Seguir editando');

      expect(find.text('612 · Régimen 612'), findsOneWidget);
      expect(find.text('Ana G'), findsOneWidget);
    });

    testWidgets('a cancelled edit leaves without asking', (tester) async {
      await open(tester);
      await typeUnsavedName(tester);
      await tapText(tester, 'Cancelar');

      await tapBack(tester);

      expect(find.text(_discardTitle), findsNothing);
      expect(find.byType(TaxpayerSettingsScreen), findsNothing);
    });

    for (final brightness in Brightness.values) {
      testWidgets('meets the tap-target, label and contrast guidelines '
          '(${brightness.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await open(tester, brightness: brightness);

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }
  });

  group('flag OFF: the old look, unchanged', () {
    testWidgets('its app bar title and section headings, no tabs', (
      tester,
    ) async {
      await open(tester, redesign: false);

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Ajustes del contribuyente'),
        ),
        findsOneWidget,
      );
      expect(find.text(_title), findsNothing);
      expect(find.text('Estudio Lumen'), findsNothing);
    });
  });
}
