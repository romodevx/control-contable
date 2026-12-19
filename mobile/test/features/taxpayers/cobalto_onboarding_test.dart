import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/widgets/cobalto/form_card.dart';
import 'package:control_contable/core/widgets/cobalto/step_header.dart';
import 'package:control_contable/features/taxpayers/presentation/activity_step.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pump_onboarding.dart';

const Set<AppModule> _cobalto = {AppModule.redesignCobalto};
const Set<AppModule> _withActivity = {
  AppModule.redesignCobalto,
  AppModule.activity,
};
const _question = '¿Persona física o persona moral?';
const _giro = '¿A qué te dedicas?';
const _required = 'Escribe este dato.';

/// RD-10.2 (Alta, identity, Regímenes, review) and RD-10.3 (the Giro
/// shell) in the Cobalto look; the onboarding flow underneath unchanged.
void main() {
  late OnboardingHarness harness;

  setUp(() => harness = OnboardingHarness());

  Future<void> open(
    WidgetTester tester, {
    Set<AppModule> modules = _cobalto,
    Brightness brightness = Brightness.light,
  }) => harness.pump(tester, alsoEnabled: modules, brightness: brightness);

  Future<void> back(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('Regresar').first);
    await tester.pumpAndSettle();
  }

  group('Alta (RD-10.2)', () {
    testWidgets('flag ON: Cobalto header and step header, the two cards and '
        'the hint; no app bar', (tester) async {
      await open(tester);

      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Alta de contribuyente'), findsOneWidget);
      expect(find.byType(CobaltoStepHeader), findsOneWidget);
      expect(find.text('Paso 1 de 4'), findsOneWidget);
      expect(find.text(_question), findsOneWidget);
      expect(find.text('Persona física'), findsOneWidget);
      expect(find.text('Persona moral'), findsOneWidget);
      expect(find.textContaining('constancia de situación fiscal'), findsOne);
    });

    testWidgets('flag OFF: the old screen under its app bar', (tester) async {
      await open(tester, modules: const {});

      expect(find.widgetWithText(AppBar, 'Nuevo contribuyente'), findsOne);
      expect(find.byType(CobaltoStepHeader), findsNothing);
      expect(find.text('Alta de contribuyente'), findsNothing);
    });

    testWidgets('flag ON: a tap on a card still moves on to the identity, '
        'its fields on one card', (tester) async {
      await open(tester);

      await tapText(tester, 'Persona física');

      expect(find.text('Paso 2 de 4'), findsOneWidget);
      expect(find.text('RFC y nombre'), findsOneWidget);
      expect(
        find.widgetWithText(CobaltoFormCard, 'Datos del contribuyente'),
        findsOneWidget,
      );
      expect(find.byType(ActivityStep), findsNothing);
    });

    testWidgets('flag ON: empty identity fields are still refused', (
      tester,
    ) async {
      await open(tester);
      await tapText(tester, 'Persona física');

      await tapText(tester, 'Siguiente');

      expect(find.text(_required), findsNWidgets(2));
      expect(find.text('Paso 2 de 4'), findsOneWidget, reason: 'stays');
    });

    testWidgets('flag ON: the regimes sit on a card with the legend', (
      tester,
    ) async {
      await open(tester);
      await passIdentity(tester);

      expect(find.text('Paso 3 de 4'), findsOneWidget);
      expect(
        find.widgetWithText(CobaltoFormCard, 'Regímenes ante el SAT'),
        findsOneWidget,
      );
      expect(find.text('Cálculo completo'), findsOneWidget);

      await tapText(tester, 'Siguiente');
      expect(find.text('Elige al menos un régimen.'), findsWidgets);
    });

    testWidgets('flag ON: the header back and the system back go one step '
        'back keeping the values; from step 1 they leave', (tester) async {
      await open(tester);
      await passIdentity(tester);

      await back(tester);
      expect(find.text('Paso 2 de 4'), findsOneWidget);
      expect(find.text('GOMA800101AB6'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Paso 1 de 4'), findsOneWidget);

      await back(tester);
      expect(find.text(_question), findsNothing);
      expect(harness.location, isNot(contains('nuevo')));
    });
  });

  group('Giro (RD-10.3)', () {
    testWidgets('module_activity and the redesign ON: the Giro is step 2 '
        'of 5, between the person type and the identity', (tester) async {
      await open(tester, modules: _withActivity);
      expect(find.text('Paso 1 de 5'), findsOneWidget);

      await tapText(tester, 'Persona física');

      expect(find.byType(ActivityStep), findsOneWidget);
      expect(find.text(_giro), findsOneWidget);
      expect(find.text('Paso 2 de 5'), findsOneWidget);
      expect(find.byKey(const ValueKey('activity-matches')), findsOneWidget);

      await _describe(tester, 'Diseño gráfico');
      await tapText(tester, 'Siguiente');
      expect(find.text('RFC y nombre'), findsOneWidget);
      expect(find.text('Paso 3 de 5'), findsOneWidget);

      await back(tester);
      expect(find.text('Diseño gráfico'), findsOneWidget, reason: 'kept');
      await back(tester);
      expect(find.text(_question), findsOneWidget);
    });

    testWidgets('the Giro is optional: "Omitir por ahora" moves on, nothing '
        'is fetched for it', (tester) async {
      await open(tester, modules: _withActivity);
      await tapText(tester, 'Persona física');
      final catalogCalls = [...harness.repository.catalogCalls];

      await tapText(tester, 'Omitir por ahora');

      expect(find.text('RFC y nombre'), findsOneWidget);
      expect(harness.repository.catalogCalls, catalogCalls);
      expect(harness.repository.creates, isEmpty);
    });

    testWidgets('the description is not sent with the taxpayer', (
      tester,
    ) async {
      await open(tester, modules: _withActivity);
      await tapText(tester, 'Persona física');
      await _describe(tester, 'Diseño gráfico');
      await tapText(tester, 'Siguiente');
      await typeInto(tester, 'Nombre para identificarlo', 'Ana');
      await typeInto(tester, 'RFC', 'GOMA800101AB6');
      await tapText(tester, 'Siguiente');
      await tapText(tester, '605 · Sueldos y salarios');
      await tapText(tester, 'Crear contribuyente');

      final sent = harness.repository.creates.single.toJson().toString();
      expect(sent, isNot(contains('Diseño')));
    });

    final absent = <String, Set<AppModule>>{
      'redesign ON, module_activity OFF': _cobalto,
      'redesign OFF, module_activity ON': {AppModule.activity},
      'both OFF': const {},
    };
    for (final MapEntry(key: name, value: modules) in absent.entries) {
      testWidgets('$name: no Giro, the flow of today', (tester) async {
        await open(tester, modules: modules);
        expect(find.text('Paso 1 de 4'), findsOneWidget);

        await tapText(tester, 'Persona física');

        expect(find.byType(ActivityStep), findsNothing);
        expect(find.text(_giro), findsNothing);
        expect(find.text('RFC y nombre'), findsOneWidget);
        expect(find.text('Paso 2 de 4'), findsOneWidget);
      });
    }
  });

  group('a11y and text scaling (flag ON)', () {
    final steps = <String, Future<void> Function(WidgetTester)>{
      'alta': (_) async {},
      'giro': (tester) => tapText(tester, 'Persona física'),
      'identity': (tester) async {
        await tapText(tester, 'Persona física');
        await tapText(tester, 'Omitir por ahora');
      },
      'regimes': (tester) async {
        await tapText(tester, 'Persona física');
        await tapText(tester, 'Omitir por ahora');
        await typeInto(tester, 'Nombre para identificarlo', 'Ana');
        await typeInto(tester, 'RFC', 'GOMA800101AB6');
        await tapText(tester, 'Siguiente');
      },
    };
    for (final MapEntry(key: name, value: reach) in steps.entries) {
      for (final brightness in Brightness.values) {
        testWidgets('$name meets the tap-target, label and contrast '
            'guidelines (${brightness.name})', (tester) async {
          final semantics = tester.ensureSemantics();
          await open(tester, modules: _withActivity, brightness: brightness);
          await reach(tester);

          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          semantics.dispose();
        });
      }
      for (final scale in [1.3, 2.0]) {
        testWidgets('$name has no overflow at text ×$scale', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await open(tester, modules: _withActivity);
          await reach(tester);

          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}

/// Types [text] into the Giro description.
Future<void> _describe(WidgetTester tester, String text) async {
  final field = find.descendant(
    of: find.byType(ActivityStep),
    matching: find.byType(TextField),
  );
  await tester.ensureVisible(field);
  await tester.enterText(field, text);
  await tester.pumpAndSettle();
}
