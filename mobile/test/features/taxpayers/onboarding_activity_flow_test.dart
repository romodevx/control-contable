import 'dart:convert';

import 'package:control_contable/api/generated/models/person_type.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/features/taxpayers/application/onboarding_flow.dart';
import 'package:control_contable/features/taxpayers/domain/chosen_activity.dart';
import 'package:flutter_test/flutter_test.dart';

import 'taxpayers_fakes.dart';

const _clientId = '0192f0c4-0000-4000-8000-000000000001';

const ChosenActivity _webDesign = ChosenActivity(
  code: '621',
  satDescription: 'Servicios de diseño de sitios web',
  label: 'Sitios web',
);

/// The Giro step (PLAN-redesign-cobalto RD-10.3, wired by LG-2.5): between
/// the person type and the identity, only while `activityEnabled` is on.
/// The chosen SAT activity (code and confirmed label) goes with the
/// create; the free-text description never does.
void main() {
  late FakeTaxpayersRepository repository;

  OnboardingFlow newFlow({bool activity = false, bool taxEngine = false}) {
    final flow = OnboardingFlow(
      repository: repository,
      newId: () => _clientId,
      clock: () => DateTime.utc(2026, 10, 13, 18),
      taxEngineEnabled: taxEngine,
    )..activityEnabled = activity;
    addTearDown(flow.dispose);
    return flow;
  }

  setUp(() => repository = FakeTaxpayersRepository());

  group('activity off (the flow of today)', () {
    test('person type → identity; four steps; back skips nothing', () {
      final flow = newFlow()..choosePersonType(PersonType.fisica);

      expect(flow.step, OnboardingStep.identity);
      expect(flow.stepNumber, 2);
      expect(flow.totalSteps, 4);
      expect(flow.back(), isTrue);
      expect(flow.step, OnboardingStep.personType);
    });
  });

  group('activity on', () {
    test('person type → activity (step 2) → identity (step 3)', () {
      final flow = newFlow(activity: true);
      expect(flow.totalSteps, 5);

      flow.choosePersonType(PersonType.fisica);
      expect(flow.step, OnboardingStep.activity);
      expect(flow.stepNumber, 2);

      flow.submitActivity(_webDesign);
      expect(flow.step, OnboardingStep.identity);
      expect(flow.stepNumber, 3);

      flow.submitIdentity(displayName: 'Ana', rfc: 'GOMA800101AB6');
      expect(flow.step, OnboardingStep.regimes);
      expect(flow.stepNumber, 4);
    });

    test('with the tax engine on too, six steps', () {
      expect(newFlow(activity: true, taxEngine: true).totalSteps, 6);
    });

    test('skipping moves on and forgets the description and the choice', () {
      final flow = newFlow(activity: true)
        ..choosePersonType(PersonType.fisica)
        ..activityDescription = 'a medias'
        ..chosenActivity = _webDesign
        ..skipActivity();

      expect(flow.step, OnboardingStep.identity);
      expect(flow.activityDescription, isEmpty);
      expect(flow.chosenActivity, isNull);
    });

    test('"Siguiente" with nothing chosen moves on with no activity', () {
      final flow = newFlow(activity: true)
        ..choosePersonType(PersonType.fisica)
        ..submitActivity(null);

      expect(flow.step, OnboardingStep.identity);
      expect(flow.chosenActivity, isNull);
    });

    test('back: identity → activity → person type, keeping the text', () {
      final flow = newFlow(activity: true)
        ..choosePersonType(PersonType.fisica)
        ..activityDescription = 'Diseño gráfico'
        ..submitActivity(_webDesign);

      expect(flow.back(), isTrue);
      expect(flow.step, OnboardingStep.activity);
      expect(flow.activityDescription, 'Diseño gráfico');
      expect(flow.chosenActivity, _webDesign);
      expect(flow.back(), isTrue);
      expect(flow.step, OnboardingStep.personType);
    });

    Future<Map<String, Object?>> createWith(
      OnboardingFlow flow, {
      ChosenActivity? chosen,
    }) async {
      flow
        ..choosePersonType(PersonType.fisica)
        ..activityDescription = 'Diseño gráfico desde casa'
        ..submitActivity(chosen)
        ..submitIdentity(displayName: 'Ana', rfc: 'GOMA800101AB6');
      await flow.submitRegimes([
        fisicaCatalog.firstWhere((regime) => regime.optionDefs.isEmpty),
      ]);
      return jsonDecode(jsonEncode(repository.creates.single))
          as Map<String, Object?>;
    }

    test('the chosen activity goes as {code, label}; the description '
        'never does', () async {
      final sent = await createWith(
        newFlow(activity: true),
        chosen: _webDesign,
      );

      expect(sent['economic_activity'], {'code': '621', 'label': 'Sitios web'});
      expect(jsonEncode(sent), isNot(contains('Diseño gráfico')));
      expect(jsonEncode(sent), isNot(contains('Servicios de diseño')));
    });

    test('nothing chosen: no economic_activity key at all', () async {
      final sent = await createWith(newFlow(activity: true));

      expect(sent.keys, isNot(contains('economic_activity')));
      expect(jsonEncode(sent), isNot(contains('Diseño')));
    });

    test('activity off: a stale choice is never sent', () async {
      final flow = newFlow()
        ..chosenActivity = _webDesign
        ..choosePersonType(PersonType.fisica)
        ..submitIdentity(displayName: 'Ana', rfc: 'GOMA800101AB6');
      await flow.submitRegimes([
        fisicaCatalog.firstWhere((regime) => regime.optionDefs.isEmpty),
      ]);

      expect(
        repository.creates.single.toJson().keys,
        isNot(contains('economic_activity')),
      );
    });

    for (final (name, failure) in [
      (
        '422 unknown_or_retired_activity',
        ApiRejected(
          code: null,
          details: [
            detail('economic_activity.code', 'unknown_or_retired_activity'),
          ],
        ),
      ),
      (
        '400 module_disabled',
        ApiValidationFailure([detail('economic_activity', 'module_disabled')]),
      ),
    ]) {
      test('$name: back to the Giro, the choice dropped, a notice', () async {
        repository.createAnswers.add(failure);
        final flow = newFlow(activity: true);

        await createWith(flow, chosen: _webDesign);

        expect(flow.step, OnboardingStep.activity);
        expect(flow.chosenActivity, isNull);
        expect(flow.notice, OnboardingNotice.activityRejected);
      });
    }
  });
}
