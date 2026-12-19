import 'package:control_contable/api/generated/models/economic_activity_selection.dart';
import 'package:control_contable/api/generated/models/taxpayer.dart';
import 'package:control_contable/api/generated/models/taxpayer_economic_activity.dart';
import 'package:control_contable/api/generated/models/taxpayer_economic_activity_source.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/features/taxpayers/presentation/activity_picker.dart';
import 'package:control_contable/features/taxpayers/presentation/settings/taxpayer_settings_screen.dart';
import 'package:control_contable/features/taxpayers/taxpayers_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/cobalto_a11y.dart';
import 'pump_onboarding.dart';
import 'taxpayers_fakes.dart';

final Taxpayer _ana = taxpayer(regimes: [heldRegime('612')]).copyWith(
  economicActivity: TaxpayerEconomicActivity(
    code: '622',
    satDescription: 'Servicios de diseño gráfico',
    label: 'Diseño de marca',
    source: TaxpayerEconomicActivitySource.ai,
    confirmedAt: DateTime.utc(2026, 12, 18),
  ),
);
final Taxpayer _bare = taxpayer(id: secondTaxpayerId, displayName: 'Lumen');

const Set<AppModule> _on = {AppModule.redesignCobalto, AppModule.activity};
const _card = 'Actividad';
const _labelField = 'Nombre corto';
const _discardTitle = '¿Descartar los cambios?';

/// LG-2.5: the "Actividad" card of Contribuyentes (Ajustes), Cobalto look,
/// `module_activity` ON: shows the activity, changes it with the catalog
/// picker (`PATCH economic_activity`), and "Quitar" clears it (`null`).
void main() {
  late OnboardingHarness harness;

  setUp(() => harness = OnboardingHarness());

  Future<void> open(
    WidgetTester tester, {
    Set<AppModule> modules = _on,
    Taxpayer? shown,
    Brightness brightness = Brightness.light,
  }) {
    final taxpayer = shown ?? _ana;
    return harness.pump(
      tester,
      location: TaxpayersRoutes.settings(taxpayer.id),
      taxpayers: [taxpayer],
      alsoEnabled: modules,
      brightness: brightness,
    );
  }

  Future<void> pickWebDesign(WidgetTester tester) async {
    await tapText(tester, 'Servicios de diseño de sitios web');
    expect(find.byType(ActivityPicker), findsNothing);
  }

  group('flags', () {
    final absent = <String, Set<AppModule>>{
      'module_activity OFF': {AppModule.redesignCobalto},
      'redesign OFF': {AppModule.activity},
      'both OFF': const {},
    };
    for (final MapEntry(key: name, value: modules) in absent.entries) {
      testWidgets('$name: no "Actividad" card', (tester) async {
        await open(tester, modules: modules);

        expect(find.byType(TaxpayerSettingsScreen), findsOneWidget);
        expect(find.text(_card), findsNothing);
        expect(find.text('Diseño de marca'), findsNothing);
      });
    }

    testWidgets('both ON: the card shows the label, the SAT description and '
        'the code, with "Cambiar" and "Quitar"', (tester) async {
      await open(tester);

      expect(find.text(_card), findsOneWidget);
      expect(find.text('Diseño de marca'), findsOneWidget);
      expect(find.text('Servicios de diseño gráfico'), findsOneWidget);
      expect(find.text('Código SAT 622'), findsOneWidget);
      expect(find.text('Cambiar'), findsOneWidget);
      expect(find.text('Quitar'), findsOneWidget);
    });

    testWidgets('no activity yet: says so and offers "Elegir actividad"', (
      tester,
    ) async {
      await open(tester, shown: _bare);

      expect(find.text('Sin actividad registrada.'), findsOneWidget);
      expect(find.text('Elegir actividad'), findsOneWidget);
      expect(find.text('Quitar'), findsNothing);
    });

    testWidgets('an archived taxpayer is read-only here', (tester) async {
      await open(
        tester,
        shown: _ana.copyWith(archivedAt: DateTime.utc(2026, 12)),
      );

      expect(find.text('Diseño de marca'), findsOneWidget);
      expect(find.text('Cambiar'), findsNothing);
      expect(find.text('Quitar'), findsNothing);
    });
  });

  group('change', () {
    testWidgets('"Cambiar" opens the same picker; the pick is confirmed '
        'with its label and saved as {code, label}', (tester) async {
      await open(tester);

      await tapText(tester, 'Cambiar');
      expect(find.byType(ActivityPicker), findsOneWidget);
      await pickWebDesign(tester);

      expect(find.text('Código SAT 621'), findsOneWidget);
      await typeInto(tester, _labelField, 'Sitios web');
      await tapText(tester, 'Guardar');

      expect(harness.repository.activityWrites, [
        const EconomicActivitySelection(code: '621', label: 'Sitios web'),
      ]);
      expect(find.text('Actividad guardada'), findsOneWidget);
      expect(find.text('Sitios web'), findsOneWidget);
      expect(find.text('Cambiar'), findsOneWidget, reason: 'closed again');
    });

    testWidgets('closing the picker changes nothing', (tester) async {
      await open(tester);

      await tapText(tester, 'Cambiar');
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();

      expect(find.text(_labelField), findsNothing);
      expect(harness.repository.activityWrites, isEmpty);
    });

    testWidgets('an empty label is refused before anything is sent', (
      tester,
    ) async {
      await open(tester);
      await tapText(tester, 'Cambiar');
      await pickWebDesign(tester);

      await typeInto(tester, _labelField, '');
      await tapText(tester, 'Guardar');

      expect(find.text('Escribe este dato.'), findsWidgets);
      expect(harness.repository.activityWrites, isEmpty);
    });

    testWidgets('a retired code (422) is said on the field', (tester) async {
      harness.repository.failNext['updateActivity'] = ApiRejected(
        code: null,
        details: [
          detail('economic_activity.code', 'unknown_or_retired_activity'),
        ],
      );
      await open(tester);
      await tapText(tester, 'Cambiar');
      await pickWebDesign(tester);

      await tapText(tester, 'Guardar');

      expect(find.textContaining('ya no está en el catálogo'), findsOneWidget);
      expect(find.text(_labelField), findsOneWidget, reason: 'stays open');
    });

    testWidgets('"Cancelar" drops the pick without asking', (tester) async {
      await open(tester);
      await tapText(tester, 'Cambiar');
      await pickWebDesign(tester);

      await tapText(tester, 'Cancelar');
      await tester.tap(find.bySemanticsLabel('Regresar'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(TaxpayerSettingsScreen), findsNothing);
      expect(harness.repository.activityWrites, isEmpty);
    });
  });

  group('unsaved changes (RD-9 guard)', () {
    testWidgets('back with a pick not saved asks; keep stays', (tester) async {
      await open(tester);
      await tapText(tester, 'Cambiar');
      await pickWebDesign(tester);

      await tester.tap(find.bySemanticsLabel('Regresar'));
      await tester.pumpAndSettle();
      expect(find.text(_discardTitle), findsOneWidget);

      await tapText(tester, 'Seguir editando');
      expect(find.byType(TaxpayerSettingsScreen), findsOneWidget);
      expect(find.text(_labelField), findsOneWidget);
    });

    testWidgets('system back with a pick not saved asks; discard leaves', (
      tester,
    ) async {
      await open(tester);
      await tapText(tester, 'Cambiar');
      await pickWebDesign(tester);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(_discardTitle), findsOneWidget);

      await tapText(tester, 'Descartar');
      expect(find.byType(TaxpayerSettingsScreen), findsNothing);
      expect(harness.repository.activityWrites, isEmpty);
    });
  });

  group('Quitar', () {
    testWidgets('clears the activity (PATCH null)', (tester) async {
      await open(tester);

      await tapText(tester, 'Quitar');

      expect(harness.repository.activityWrites, [null]);
      expect(find.text('Actividad quitada'), findsOneWidget);
      expect(find.text('Sin actividad registrada.'), findsOneWidget);
      expect(find.text('Elegir actividad'), findsOneWidget);
    });

    testWidgets('a failure is said and the activity stays', (tester) async {
      harness.repository.failNext['updateActivity'] = const ApiUnreachable();
      await open(tester);

      await tapText(tester, 'Quitar');

      expect(find.text('Diseño de marca'), findsOneWidget);
      expect(find.text('Actividad quitada'), findsNothing);
    });
  });

  group('a11y (×2 text, light and dark)', () {
    cobaltoA11ySweep('the Actividad card', (tester, brightness) async {
      await open(tester, brightness: brightness);
    });

    cobaltoA11ySweep('the Actividad card while changing', (
      tester,
      brightness,
    ) async {
      await open(tester, brightness: brightness);
      await tapText(tester, 'Cambiar');
      await pickWebDesign(tester);
    });
  });
}
