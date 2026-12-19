import 'dart:convert';

import 'package:control_contable/api/generated/models/warning.dart';
import 'package:control_contable/api/generated/models/warning_code.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/widgets/cobalto/form_card.dart';
import 'package:control_contable/core/widgets/cobalto/step_header.dart';
import 'package:control_contable/features/taxpayers/presentation/activity_step.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/cobalto_a11y.dart';
import 'pump_onboarding.dart';
import 'taxpayers_fakes.dart';

const Set<AppModule> _cobalto = {AppModule.redesignCobalto};

/// The Giro with its AI description (LG-2.5: the description field
/// exists only with `module_aiassist`; cobalto_giro_test covers the rest).
const Set<AppModule> _withActivity = {
  AppModule.redesignCobalto,
  AppModule.activity,
  AppModule.aiAssist,
};
const _question = '¿Persona física o persona moral?';
const _giro = '¿A qué te dedicas?';
const _required = 'Escribe este dato.';
const _description = 'Diseño gráfico';
const _rfcMismatch = Warning(
  code: WarningCode.rfcCheckDigitMismatch,
  field: 'rfc',
  message: 'Check digit mismatch.',
);

/// Taps the catalog row of the regime [code].
Future<void> _pick(WidgetTester tester, String code) async {
  final row = find.textContaining('$code ·').first;
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
}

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
      expect(find.byKey(const ValueKey('activity-browse')), findsOneWidget);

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

    /// Creates Ana (605) with the Giro [described] or skipped, and answers
    /// the exact JSON the create sent.
    Future<Map<String, dynamic>> createAna(
      WidgetTester tester, {
      required Set<AppModule> modules,
      String? described,
    }) async {
      await open(tester, modules: modules);
      await tapText(tester, 'Persona física');
      if (described != null) {
        await _describe(tester, described);
        await tapText(tester, 'Siguiente');
      }
      await typeInto(tester, 'Nombre para identificarlo', 'Ana');
      await typeInto(tester, 'RFC', 'GOMA800101AB6');
      await tapText(tester, 'Siguiente');
      await tapText(tester, '605 · Sueldos y salarios');
      await tapText(tester, 'Crear contribuyente');
      return jsonDecode(jsonEncode(harness.repository.creates.single))
          as Map<String, dynamic>;
    }

    testWidgets('a description typed but nothing chosen: the create '
        'payload is exactly the one without a Giro', (tester) async {
      final sent = await createAna(
        tester,
        modules: _withActivity,
        described: _description,
      );

      expect(sent, {
        'id': sent['id'],
        'person_type': 'fisica',
        'rfc': 'GOMA800101AB6',
        'display_name': 'Ana',
        'regimes': [
          {'regime_code': '605'},
        ],
      });
      expect(jsonEncode(sent), isNot(contains('Diseño')));
    });

    testWidgets('dirty path: a typed description survives back and forth, '
        '"Omitir por ahora" forgets it, leaving from step 1 asks nothing', (
      tester,
    ) async {
      await open(tester, modules: _withActivity);
      await tapText(tester, 'Persona física');
      await _describe(tester, _description);

      await back(tester);
      expect(find.text(_question), findsOneWidget);
      await tapText(tester, 'Persona física');
      expect(find.text(_description), findsOneWidget, reason: 'kept');

      await tapText(tester, 'Omitir por ahora');
      await back(tester);
      expect(find.byType(ActivityStep), findsOneWidget);
      expect(find.text(_description), findsNothing, reason: 'forgotten');

      // Nothing saved yet and the description is never sent: no guard
      // (RD-11.1 decision, same as the old onboarding).
      await _describe(tester, _description);
      await back(tester);
      await back(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text(_question), findsNothing);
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
    Future<void> toIdentity(
      WidgetTester tester, {
      String card =
          'Persona '
          'física',
    }) async {
      await tapText(tester, card);
      await tapText(tester, 'Omitir por ahora');
    }

    Future<void> toRegimes(
      WidgetTester tester, {
      String card = 'Persona física',
      String rfc = 'GOMA800101AB6',
    }) async {
      await toIdentity(tester, card: card);
      await typeInto(tester, 'Nombre para identificarlo', 'Ana');
      await typeInto(tester, 'RFC', rfc);
      await tapText(tester, 'Siguiente');
    }

    final steps = <String, Future<void> Function(WidgetTester)>{
      'alta': (_) async {},
      'giro': (tester) => tapText(tester, 'Persona física'),
      'identity': toIdentity,
      'regimes': toRegimes,
      'options': (tester) async {
        await toRegimes(tester);
        await _pick(tester, '606');
        await tapText(tester, 'Siguiente');
        expect(find.textContaining('Régimen 1 de 1'), findsOneWidget);
      },
      'review': (tester) async {
        harness.repository.createAnswers.add(
          taxpayer(warnings: [_rfcMismatch]),
        );
        await toRegimes(tester);
        await _pick(tester, '626');
        await tapText(tester, 'Crear contribuyente');
        expect(find.text('Revisa que tu RFC esté bien escrito'), findsOne);
      },
      'taxInputs': (tester) async {
        await toRegimes(tester, card: 'Persona moral', rfc: 'ABC680524P76');
        await _pick(tester, '601');
        await tapText(tester, 'Siguiente');
        await tapText(tester, 'Crear contribuyente');
        expect(find.textContaining('Opcional. Con estos datos'), findsOne);
      },
    };
    const modules = {..._withActivity, AppModule.taxEngine};
    for (final MapEntry(key: name, value: reach) in steps.entries) {
      for (final scale in [1.0, 1.3, cobaltoSweepScale]) {
        for (final brightness in Brightness.values) {
          testWidgets('$name at text ×$scale (${brightness.name}): targets, '
              'labels, contrast and no overflow', (tester) async {
            final semantics = tester.ensureSemantics();
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            await open(tester, modules: modules, brightness: brightness);
            await reach(tester);

            expect(tester.takeException(), isNull);
            await expectCobaltoGuidelines(tester);
            semantics.dispose();
          });
        }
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
