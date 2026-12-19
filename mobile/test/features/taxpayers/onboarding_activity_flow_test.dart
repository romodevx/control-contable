import 'package:control_contable/api/generated/models/person_type.dart';
import 'package:control_contable/features/taxpayers/application/onboarding_flow.dart';
import 'package:flutter_test/flutter_test.dart';

import 'taxpayers_fakes.dart';

const _clientId = '0192f0c4-0000-4000-8000-000000000001';

/// The Giro step (PLAN-redesign-cobalto RD-10.3): a UI shell between the
/// person type and the identity, only while `activityEnabled` is on.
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

      flow.submitActivity('Diseño gráfico');
      expect(flow.step, OnboardingStep.identity);
      expect(flow.stepNumber, 3);

      flow.submitIdentity(displayName: 'Ana', rfc: 'GOMA800101AB6');
      expect(flow.step, OnboardingStep.regimes);
      expect(flow.stepNumber, 4);
    });

    test('with the tax engine on too, six steps', () {
      expect(newFlow(activity: true, taxEngine: true).totalSteps, 6);
    });

    test('skipping moves on and forgets the description', () {
      final flow = newFlow(activity: true)
        ..choosePersonType(PersonType.fisica)
        ..activityDescription = 'a medias'
        ..skipActivity();

      expect(flow.step, OnboardingStep.identity);
      expect(flow.activityDescription, isEmpty);
    });

    test('back: identity → activity → person type, keeping the text', () {
      final flow = newFlow(activity: true)
        ..choosePersonType(PersonType.fisica)
        ..submitActivity('Diseño gráfico');

      expect(flow.back(), isTrue);
      expect(flow.step, OnboardingStep.activity);
      expect(flow.activityDescription, 'Diseño gráfico');
      expect(flow.back(), isTrue);
      expect(flow.step, OnboardingStep.personType);
    });

    test('the description is never sent with the taxpayer', () async {
      final flow = newFlow(activity: true)
        ..choosePersonType(PersonType.fisica)
        ..submitActivity('Diseño gráfico')
        ..submitIdentity(displayName: 'Ana', rfc: 'GOMA800101AB6');

      await flow.submitRegimes([
        fisicaCatalog.firstWhere((regime) => regime.optionDefs.isEmpty),
      ]);

      final sent = repository.creates.single.toJson().toString();
      expect(sent, isNot(contains('Diseño')));
      expect(
        repository.creates.single.toJson().keys,
        isNot(contains('activity')),
      );
    });
  });
}
