import 'dart:convert';

import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/features/ai_assist/presentation/cobalto/ai_consent_cobalto.dart';
import 'package:control_contable/features/taxpayers/presentation/activity_picker.dart';
import 'package:control_contable/features/taxpayers/presentation/activity_step.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/cobalto_a11y.dart';
import 'activity_fakes.dart';
import 'pump_onboarding.dart';

const Set<AppModule> _giro = {AppModule.redesignCobalto, AppModule.activity};
const Set<AppModule> _giroAi = {..._giro, AppModule.aiAssist};
const _title = '¿A qué te dedicas?';
const _suggest = 'Sugerir con IA';
const _browse = 'Buscar en el catálogo del SAT';
const _labelField = 'Nombre corto';
const _description = 'Diseño gráfico para negocios';

/// LG-2.5: the Giro step wired to the SAT catalog and the AI suggestions,
/// in the Cobalto look.
void main() {
  late OnboardingHarness harness;
  var keys = 0;

  setUp(() {
    harness = OnboardingHarness();
    keys = 0;
  });

  /// Opens the onboarding with [modules] and moves to the Giro (when it is
  /// offered).
  Future<void> openGiro(
    WidgetTester tester, {
    Set<AppModule> modules = _giroAi,
    Brightness brightness = Brightness.light,
  }) async {
    await harness.pump(
      tester,
      alsoEnabled: modules,
      brightness: brightness,
      newId: () => keys++ == 0 ? testClientId : 'idem-${keys - 1}',
    );
    await tapText(tester, 'Persona física');
  }

  Finder descriptionField() => find.descendant(
    of: find.byType(ActivityStep),
    matching: find.byType(TextField),
  );

  Future<void> describe(WidgetTester tester, String text) async {
    final field = descriptionField().first;
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
    await tester.pumpAndSettle();
  }

  Future<void> suggest(
    WidgetTester tester, [
    String text = _description,
  ]) async {
    await describe(tester, text);
    await tapText(tester, _suggest);
  }

  /// From the identity, finishes the onboarding as Ana (605) and answers
  /// the create's JSON.
  Future<Map<String, dynamic>> finishFromIdentity(WidgetTester tester) async {
    await typeInto(tester, 'Nombre para identificarlo', 'Ana');
    await typeInto(tester, 'RFC', 'GOMA800101AB6');
    await tapText(tester, 'Siguiente');
    await tapText(tester, '605 · Sueldos y salarios');
    await tapText(tester, 'Crear contribuyente');
    return jsonDecode(jsonEncode(harness.repository.creates.single))
        as Map<String, dynamic>;
  }

  /// From the Giro, "Siguiente" and [finishFromIdentity].
  Future<Map<String, dynamic>> finishAsAna(WidgetTester tester) async {
    await tapText(tester, 'Siguiente');
    final sent = await finishFromIdentity(tester);
    return sent;
  }

  group('flags: activity × redesign × aiassist', () {
    for (final activity in [true, false]) {
      for (final redesign in [true, false]) {
        for (final ai in [true, false]) {
          final modules = {
            if (activity) AppModule.activity,
            if (redesign) AppModule.redesignCobalto,
            if (ai) AppModule.aiAssist,
          };
          final name =
              'activity ${activity ? 'ON' : 'OFF'}, redesign '
              '${redesign ? 'ON' : 'OFF'}, aiassist ${ai ? 'ON' : 'OFF'}';
          final offered = activity && redesign;
          testWidgets('$name: Giro ${offered ? 'offered' : 'absent'}'
              '${offered ? ', AI action ${ai ? 'shown' : 'hidden'}' : ''}', (
            tester,
          ) async {
            await openGiro(tester, modules: modules);

            if (!offered) {
              expect(find.byType(ActivityStep), findsNothing);
              expect(find.text(_title), findsNothing);
              expect(find.text('RFC y nombre'), findsOneWidget);
              return;
            }
            expect(find.byType(ActivityStep), findsOneWidget);
            expect(find.text('Paso 2 de 5'), findsOneWidget);
            expect(find.text(_browse), findsOneWidget);
            expect(find.text(_suggest), ai ? findsOneWidget : findsNothing);
            expect(
              descriptionField(),
              ai ? findsOneWidget : findsNothing,
              reason: 'the description exists only for the AI',
            );
            expect(harness.activities.searches, isEmpty);
            expect(harness.activities.suggests, isEmpty);
          });
        }
      }
    }
  });

  group('Sugerir con IA', () {
    testWidgets('consent given: the one-line description is sent, 1–3 '
        'chips with the label and the SAT description', (tester) async {
      await openGiro(tester);

      await suggest(tester, 'Diseño gráfico\npara negocios');

      expect(harness.activities.suggests, [
        (description: _description, idempotencyKey: 'idem-1'),
      ]);
      expect(find.byKey(const ValueKey('activity-suggestions')), findsOne);
      expect(find.text('Diseño de marca'), findsOneWidget);
      expect(find.text('Servicios de diseño gráfico'), findsOneWidget);
      expect(find.text('Código SAT 622'), findsOneWidget);
      expect(find.text('Sitios web'), findsOneWidget);
      expect(find.byType(CobaltoAiConsent), findsNothing);
    });

    testWidgets('each tap is a new Idempotency-Key', (tester) async {
      await openGiro(tester);

      await suggest(tester);
      await tapText(tester, _suggest);

      expect(harness.activities.suggests.map((call) => call.idempotencyKey), [
        'idem-1',
        'idem-2',
      ]);
    });

    testWidgets('no consent: the notice first, nothing sent; accepting '
        'sends and shows the chips', (tester) async {
      harness.ai.accepted = false;
      await openGiro(tester);

      await suggest(tester);

      expect(find.byType(CobaltoAiConsent), findsOneWidget);
      expect(find.textContaining('Para sugerir tu actividad'), findsOne);
      expect(harness.activities.suggests, isEmpty);

      await tapText(tester, 'Aceptar y continuar');

      expect(find.byType(CobaltoAiConsent), findsNothing);
      expect(harness.ai.acceptedVersions, ['v3']);
      expect(harness.activities.suggests.single.description, _description);
      expect(find.text('Diseño de marca'), findsOneWidget);
    });

    testWidgets('no consent, declined: nothing sent, the catalog remains', (
      tester,
    ) async {
      harness.ai.accepted = false;
      await openGiro(tester);

      await suggest(tester);
      await tapText(tester, 'Cancelar');

      expect(find.byType(CobaltoAiConsent), findsNothing);
      expect(harness.activities.suggests, isEmpty);
      expect(find.text('Diseño de marca'), findsNothing);
      expect(find.text(_browse), findsOneWidget);
    });

    final errors = <String, (Exception, String)>{
      '400 no_match': (
        apiError(
          400,
          details: [
            {'field': 'description', 'code': 'no_match', 'message': 'x'},
          ],
        ),
        'Descríbela de otra forma',
      ),
      '400 invalid_description': (
        apiError(400, code: 'invalid_description'),
        'en una sola línea',
      ),
      '409': (apiError(409, code: 'idempotency_conflict'), 'ya se procesó'),
      '429 rate_limited': (
        apiError(429, code: 'rate_limited', retryAfter: '42'),
        'Intenta de nuevo en 42 segundos',
      ),
      '429 quota_exhausted': (
        apiError(429, code: 'quota_exhausted', retryAfter: '600'),
        'límite de consultas con IA',
      ),
      '503': (
        apiError(503, code: 'upstream_unavailable'),
        'no está disponible ahora',
      ),
      'offline': (offlineError(), 'Sin conexión'),
    };
    for (final MapEntry(key: name, value: (error, message)) in errors.entries) {
      testWidgets('$name: said in Spanish, no chips', (tester) async {
        harness.activities.suggestFailures.add(error);
        await openGiro(tester);

        await suggest(tester);

        expect(find.textContaining(message), findsOneWidget);
        expect(
          find.byKey(const ValueKey('activity-suggestions')),
          findsNothing,
        );
      });
    }

    testWidgets('429: the action waits the Retry-After, then comes back', (
      tester,
    ) async {
      harness.activities.suggestFailures.add(
        apiError(429, code: 'rate_limited', retryAfter: '42'),
      );
      await openGiro(tester);
      await suggest(tester);

      FilledButton action() => tester.widget<FilledButton>(
        find.ancestor(
          of: find.text(_suggest),
          matching: find.byType(FilledButton),
        ),
      );
      expect(action().onPressed, isNull);

      await tester.pump(const Duration(seconds: 41));
      expect(action().onPressed, isNull);
      await tester.pump(const Duration(seconds: 1));
      expect(action().onPressed, isNotNull);
    });

    testWidgets('fewer than 3 letters: asks for more, sends nothing', (
      tester,
    ) async {
      await openGiro(tester);

      await suggest(tester, 'ab');

      expect(find.textContaining('al menos 3 letras'), findsOneWidget);
      expect(harness.activities.suggests, isEmpty);
    });

    testWidgets('a chip chosen: its label is confirmed (editable) and sent '
        'with the code; the description never is', (tester) async {
      await openGiro(tester);
      await suggest(tester);

      await tapText(tester, 'Diseño de marca');

      expect(find.byKey(const ValueKey('activity-chosen')), findsOneWidget);
      await typeInto(tester, _labelField, 'Branding');
      final sent = await finishAsAna(tester);

      expect(sent, {
        'id': testClientId,
        'person_type': 'fisica',
        'rfc': 'GOMA800101AB6',
        'display_name': 'Ana',
        'economic_activity': {'code': '622', 'label': 'Branding'},
        'regimes': [
          {'regime_code': '605'},
        ],
      });
      expect(jsonEncode(sent), isNot(contains('para negocios')));
    });

    testWidgets('an emptied label is asked for before moving on', (
      tester,
    ) async {
      await openGiro(tester);
      await suggest(tester);
      await tapText(tester, 'Diseño de marca');

      await typeInto(tester, _labelField, '');
      await tapText(tester, 'Siguiente');

      expect(find.text('Escribe este dato.'), findsWidgets);
      expect(find.byType(ActivityStep), findsOneWidget);
    });
  });

  group('the catalog picker', () {
    Future<void> openPicker(WidgetTester tester) async {
      await tapText(tester, _browse);
      expect(find.byType(ActivityPicker), findsOneWidget);
    }

    testWidgets('lists the catalog (description and code); "Ver más" '
        'follows the cursor', (tester) async {
      await openGiro(tester, modules: _giro);
      await openPicker(tester);

      expect(harness.activities.searches, [
        (query: '', cursor: null, limit: 20),
      ]);
      expect(find.text('Servicios de diseño de sitios web'), findsOneWidget);
      expect(find.text('Código SAT 621'), findsOneWidget);

      await tapText(tester, 'Ver más');

      expect(harness.activities.searches.last.cursor, secondPageCursor);
      expect(find.text('Elaboración de pan y pasteles'), findsOneWidget);
      expect(find.text('Ver más'), findsNothing);
    });

    testWidgets('typing is debounced: one search 350 ms after the last '
        'keystroke', (tester) async {
      await openGiro(tester, modules: _giro);
      await openPicker(tester);
      harness.activities.searches.clear();
      final field = find.byKey(const ValueKey('activity-search'));

      await tester.enterText(field, 'di');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(field, 'diseño');
      await tester.pump(const Duration(milliseconds: 349));
      expect(harness.activities.searches, isEmpty);

      await tester.pump(const Duration(milliseconds: 1));
      await tester.pumpAndSettle();
      expect(harness.activities.searches, [
        (query: 'diseño', cursor: null, limit: 20),
      ]);
      expect(find.text('Elaboración de pan y pasteles'), findsNothing);
    });

    testWidgets('a search with no rows says so', (tester) async {
      await openGiro(tester, modules: _giro);
      await openPicker(tester);

      await tester.enterText(
        find.byKey(const ValueKey('activity-search')),
        'zzz',
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 400));

      expect(find.textContaining('No encontramos actividades'), findsOne);
    });

    testWidgets('offline: said, and "Reintentar" loads it', (tester) async {
      harness.activities.searchFailures.add(const ApiUnreachable());
      await openGiro(tester, modules: _giro);
      await openPicker(tester);

      expect(find.textContaining('Sin conexión'), findsOneWidget);
      await tapText(tester, 'Reintentar');
      expect(find.text('Código SAT 621'), findsOneWidget);
    });

    testWidgets('a row chosen: the picker closes, its label starts as the '
        'SAT description; the create sends code and label', (tester) async {
      await openGiro(tester, modules: _giro);
      await openPicker(tester);

      await tapText(tester, 'Servicios de diseño de sitios web');

      expect(find.byType(ActivityPicker), findsNothing);
      expect(find.byKey(const ValueKey('activity-chosen')), findsOneWidget);
      final sent = await finishAsAna(tester);
      expect(sent['economic_activity'], {
        'code': '621',
        'label': 'Servicios de diseño de sitios web',
      });
    });

    testWidgets('closing it chooses nothing', (tester) async {
      await openGiro(tester, modules: _giro);
      await openPicker(tester);

      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();

      expect(find.byType(ActivityPicker), findsNothing);
      expect(find.byKey(const ValueKey('activity-chosen')), findsNothing);
    });

    testWidgets('the choice survives back and forth; skipping drops it', (
      tester,
    ) async {
      await openGiro(tester, modules: _giro);
      await openPicker(tester);
      await tapText(tester, 'Servicios de diseño de sitios web');
      await typeInto(tester, _labelField, 'Webs');

      await tapText(tester, 'Siguiente');
      await tester.tap(find.bySemanticsLabel('Regresar').first);
      await tester.pumpAndSettle();
      expect(find.text('Webs'), findsOneWidget);

      await tapText(tester, 'Omitir por ahora');
      final sent = await finishFromIdentity(tester);
      expect(sent.keys, isNot(contains('economic_activity')));
    });
  });

  group('a11y (×2 text, light and dark)', () {
    cobaltoA11ySweep('Giro with chips and a chosen activity', (
      tester,
      brightness,
    ) async {
      await openGiro(tester, brightness: brightness);
      await suggest(tester);
      await tapText(tester, 'Diseño de marca');
    });

    cobaltoA11ySweep('Giro without AI', (tester, brightness) async {
      await openGiro(tester, modules: _giro, brightness: brightness);
    });

    cobaltoA11ySweep('the catalog picker', (tester, brightness) async {
      await openGiro(tester, modules: _giro, brightness: brightness);
      await tapText(tester, _browse);
    });
  });
}
