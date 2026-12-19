import 'package:control_contable/features/taxpayers/application/activity_suggestion.dart';
import 'package:flutter_test/flutter_test.dart';

import 'activity_fakes.dart';

/// LG-2.5: "Sugerir con IA" (`POST /v1/economic-activity-suggestions`):
/// consent before any text leaves, one-line description, a fresh
/// Idempotency-Key per user action, and every error the contract lists.
void main() {
  late FakeEconomicActivityRepository repository;
  late FakeConsentAiRepository ai;
  late FakeTimers timers;
  late ActivitySuggestionController controller;
  var ids = 0;

  ActivitySuggestionController build({bool consented = true}) {
    ai.accepted = consented;
    final built = ActivitySuggestionController(
      repository: repository,
      ai: ai,
      newId: () => 'key-${++ids}',
      startTimer: timers.start,
    );
    addTearDown(built.dispose);
    return built;
  }

  setUp(() {
    ids = 0;
    repository = FakeEconomicActivityRepository();
    ai = FakeConsentAiRepository();
    timers = FakeTimers();
    controller = build();
  });

  test('with consent: posts the one-line description, shows 1–3 '
      'suggestions', () async {
    await controller.suggest('Diseño gráfico\npara negocios ');

    expect(repository.suggests, [
      (description: 'Diseño gráfico para negocios', idempotencyKey: 'key-1'),
    ]);
    expect(controller.status, ActivitySuggestionStatus.complete);
    expect(controller.suggestions, twoSuggestions);
  });

  test('a fresh Idempotency-Key per user action, also on a retry', () async {
    repository.suggestFailures.add(apiError(503, code: 'upstream_unavailable'));

    await controller.suggest('Diseño gráfico');
    await controller.suggest('Diseño gráfico');

    expect(repository.suggests.map((call) => call.idempotencyKey), [
      'key-1',
      'key-2',
    ]);
  });

  test('fewer than 3 characters: nothing is sent', () async {
    await controller.suggest(' a\n ');

    expect(repository.suggests, isEmpty);
    expect(controller.failure, ActivitySuggestionFailure.tooShort);
  });

  test('more than 300 characters are cut to 300 before sending', () async {
    await controller.suggest('a' * 400);

    expect(repository.suggests.single.description.runes.length, 300);
  });

  group('consent', () {
    test(
      'without consent: nothing is sent, the notice is asked first',
      () async {
        controller = build(consented: false);

        await controller.suggest('Diseño gráfico');

        expect(controller.status, ActivitySuggestionStatus.needsConsent);
        expect(repository.suggests, isEmpty);
      },
    );

    test('accepting records the notice version, then sends', () async {
      controller = build(consented: false);
      await controller.suggest('Diseño gráfico');

      await controller.acceptConsentAndContinue();

      expect(ai.acceptedVersions, ['v3']);
      expect(repository.suggests.single.description, 'Diseño gráfico');
      expect(controller.status, ActivitySuggestionStatus.complete);
    });

    test('declining sends nothing and goes back to idle', () async {
      controller = build(consented: false);
      await controller.suggest('Diseño gráfico');

      controller.cancelConsent();

      expect(controller.status, ActivitySuggestionStatus.idle);
      expect(repository.suggests, isEmpty);
    });

    test('a failed consent save is a failure, nothing sent', () async {
      controller = build(consented: false);
      await controller.suggest('Diseño gráfico');
      ai.acceptFailure = Exception('down');

      await controller.acceptConsentAndContinue();

      expect(controller.failure, ActivitySuggestionFailure.consentSaveFailed);
      expect(repository.suggests, isEmpty);
    });

    test('the server asking for consent (403) opens the notice', () async {
      repository.suggestFailures.add(apiError(403, code: 'consent_required'));

      await controller.suggest('Diseño gráfico');

      expect(controller.status, ActivitySuggestionStatus.needsConsent);
    });

    test('accepting after the server asked for consent (403) sends once more '
        'with a new key and completes', () async {
      repository.suggestFailures.add(apiError(403, code: 'consent_required'));
      await controller.suggest('Diseño gráfico');

      await controller.acceptConsentAndContinue();

      expect(repository.suggests.map((call) => call.description), [
        'Diseño gráfico',
        'Diseño gráfico',
      ]);
      expect(
        repository.suggests.map((call) => call.idempotencyKey).toSet(),
        hasLength(2),
      );
      expect(controller.status, ActivitySuggestionStatus.complete);
    });

    test(
      'a consent check that cannot reach the server sends nothing',
      () async {
        ai.quotaFailure = offlineError();

        await controller.suggest('Diseño gráfico');

        expect(controller.failure, ActivitySuggestionFailure.connectionFailed);
        expect(repository.suggests, isEmpty);
      },
    );
  });

  group('errors', () {
    final cases = {
      '400 no_match': (
        apiError(
          400,
          details: [
            {'field': 'description', 'code': 'no_match', 'message': 'x'},
          ],
        ),
        ActivitySuggestionFailure.noMatch,
      ),
      '400 invisible_characters': (
        apiError(
          400,
          details: [
            {
              'field': 'description',
              'code': 'invisible_characters',
              'message': 'x',
            },
          ],
        ),
        ActivitySuggestionFailure.invalidDescription,
      ),
      '400 invalid_description': (
        apiError(400, code: 'invalid_description'),
        ActivitySuggestionFailure.invalidDescription,
      ),
      '400 module_disabled': (
        apiError(
          400,
          details: [
            {'field': 'description', 'code': 'module_disabled', 'message': 'x'},
          ],
        ),
        ActivitySuggestionFailure.invalidDescription,
      ),
      '409 idempotency_conflict': (
        apiError(409, code: 'idempotency_conflict'),
        ActivitySuggestionFailure.alreadyProcessed,
      ),
      '503 upstream_unavailable': (
        apiError(503, code: 'upstream_unavailable'),
        ActivitySuggestionFailure.serviceUnavailable,
      ),
      'offline': (offlineError(), ActivitySuggestionFailure.connectionFailed),
      '500': (
        apiError(500, code: 'internal'),
        ActivitySuggestionFailure.unexpected,
      ),
    };
    for (final MapEntry(key: name, value: (error, failure)) in cases.entries) {
      test('$name → $failure', () async {
        repository.suggestFailures.add(error);

        await controller.suggest('Diseño gráfico');

        expect(controller.status, ActivitySuggestionStatus.failed);
        expect(controller.failure, failure);
        expect(controller.suggestions, isEmpty);
      });
    }

    test('429 rate_limited waits the Retry-After before another try', () async {
      repository.suggestFailures.add(
        apiError(429, code: 'rate_limited', retryAfter: '42'),
      );

      await controller.suggest('Diseño gráfico');

      expect(controller.failure, ActivitySuggestionFailure.rateLimited);
      expect(controller.retryAfter, const Duration(seconds: 42));
      expect(controller.coolingDown, isTrue);
      expect(timers.pending.single.duration, const Duration(seconds: 42));

      await controller.suggest('Diseño gráfico');
      expect(repository.suggests, hasLength(1), reason: 'still waiting');

      timers.fireAll();
      expect(controller.coolingDown, isFalse);
      await controller.suggest('Diseño gráfico');
      expect(repository.suggests, hasLength(2));
    });

    test('429 quota_exhausted is its own message, with the wait', () async {
      repository.suggestFailures.add(
        apiError(429, code: 'quota_exhausted', retryAfter: '3600'),
      );

      await controller.suggest('Diseño gráfico');

      expect(controller.failure, ActivitySuggestionFailure.quotaExhausted);
      expect(controller.retryAfter, const Duration(hours: 1));
    });

    test('429 without a readable Retry-After waits 60 s', () async {
      repository.suggestFailures.add(apiError(429, code: 'rate_limited'));

      await controller.suggest('Diseño gráfico');

      expect(controller.retryAfter, const Duration(seconds: 60));
    });
  });
}
