import 'dart:async';
import 'dart:io';

import 'package:control_contable/api/generated/models/access_level.dart';
import 'package:control_contable/api/generated/models/ai_consent_state.dart';
import 'package:control_contable/api/generated/models/ai_quota.dart';
import 'package:control_contable/api/generated/models/ai_quota_counter.dart';
import 'package:control_contable/api/generated/models/ai_quota_state.dart';
import 'package:control_contable/api/generated/models/deductibility_advice.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_request.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_source.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_verdict.dart';
import 'package:control_contable/api/generated/models/document_draft.dart';
import 'package:control_contable/api/generated/models/payment_method.dart';
import 'package:control_contable/features/ai_assist/application/ai_advice_controller.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repository implements AiAssistRepository {
  AiQuota quota = const AiQuota(
    scans: AiQuotaCounter(used: 0, limit: 10),
    advice: AiQuotaCounter(used: 10, limit: 10),
    accessLevel: AccessLevel.trial,
    resetsAt: null,
    upgradeRequired: true,
    consent: AiConsentState(currentVersion: 'v2', accepted: false),
  );
  final keys = <String>[];
  final requests = <DeductibilityAdviceRequest>[];
  final consents = <String>[];
  final results = <Object>[];
  Completer<DeductibilityAdvice>? pending;
  bool failConsent = false;

  @override
  Future<AiQuota> getQuota() async => quota;

  @override
  Future<void> acceptConsent(String version) async {
    if (failConsent) throw Exception('consent');
    consents.add(version);
  }

  @override
  Future<DocumentDraft> upload({
    required File file,
    required String idempotencyKey,
    required String taxpayerId,
  }) => throw UnimplementedError();

  @override
  Future<DeductibilityAdvice> advise({
    required String taxpayerId,
    required String idempotencyKey,
    required DeductibilityAdviceRequest request,
  }) async {
    keys.add(idempotencyKey);
    requests.add(request);
    if (pending case final completer?) return await completer.future;
    final next = results.removeAt(0);
    if (next is Exception) throw next;
    return next as DeductibilityAdvice;
  }
}

const _request = DeductibilityAdviceRequest(
  regimeCode: '612',
  description: 'Gasolina',
  amountCents: 50000,
  paymentMethod: PaymentMethod.cardDebit,
  hasCfdi: true,
  paidOn: '2026-12-01',
);

const _advice = DeductibilityAdvice(
  verdict: DeductibilityAdviceVerdict.deducible,
  reasons: ['Razón'],
  legalBasis: 'LISR 27',
  conditions: ['Conserva el CFDI y el comprobante de pago.'],
  legend: 'Esto es un aproximado.',
  source: DeductibilityAdviceSource.rulesAi,
  suggestedCategoryCode: 'combustible',
  quota: AiQuotaState(
    used: 1,
    limit: 10,
    resetsAt: null,
    upgradeRequired: false,
  ),
);

DioException _error(int status, String code, {String? retryAfter}) =>
    DioException(
      requestOptions: RequestOptions(),
      response: Response<Object?>(
        requestOptions: RequestOptions(),
        statusCode: status,
        data: {
          'error': {'code': code},
        },
        headers: Headers.fromMap({
          if (retryAfter != null) 'Retry-After': [retryAfter],
        }),
      ),
    );

void main() {
  late _Repository repository;
  late AiAdviceController controller;
  var id = 0;

  setUp(() {
    id = 0;
    repository = _Repository();
    controller = AiAdviceController(
      repository: repository,
      newId: () => 'key-${++id}',
    );
  });

  tearDown(() => controller.dispose());

  test('returns advice for the request', () async {
    repository.results.add(_advice);

    await controller.ask(taxpayerId: 't1', request: _request);

    expect(controller.status, AiAdviceStatus.complete);
    expect(controller.result, _advice);
    expect(repository.keys, ['key-1']);
    expect(repository.requests.single, _request);
  });

  test(
    'a 403 consent_required asks consent, then resends the same key',
    () async {
      repository.results
        ..add(_error(403, 'consent_required'))
        ..add(_advice);

      await controller.ask(taxpayerId: 't1', request: _request);
      expect(controller.status, AiAdviceStatus.needsConsent);

      await controller.acceptConsentAndContinue();

      expect(repository.consents, ['v2']);
      expect(repository.keys, ['key-1', 'key-1']);
      expect(controller.result, _advice);
    },
  );

  test('cancelling consent returns to idle without sending again', () async {
    repository.results.add(_error(403, 'consent_required'));

    await controller.ask(taxpayerId: 't1', request: _request);
    controller.cancelConsent();

    expect(controller.status, AiAdviceStatus.idle);
    expect(repository.keys, ['key-1']);
  });

  test(
    'retry after a failure reuses the key; a new ask uses a new one',
    () async {
      repository.results
        ..add(_error(503, 'upstream_unavailable'))
        ..add(_advice)
        ..add(_advice);

      await controller.ask(taxpayerId: 't1', request: _request);
      expect(controller.failure, AiAdviceFailure.serviceUnavailable);
      await controller.retry();
      await controller.ask(taxpayerId: 't1', request: _request);

      expect(repository.keys, ['key-1', 'key-1', 'key-2']);
    },
  );

  final cases = <(DioException, AiAdviceFailure)>[
    (_error(409, 'idempotency_conflict'), AiAdviceFailure.alreadyProcessed),
    (_error(429, 'quota_exhausted'), AiAdviceFailure.quotaExhaustedUpgrade),
    (
      _error(429, 'rate_limited', retryAfter: '12'),
      AiAdviceFailure.rateLimited,
    ),
    (_error(422, 'regime_not_active'), AiAdviceFailure.invalidRequest),
    (_error(400, 'validation_failed'), AiAdviceFailure.invalidRequest),
    (_error(500, 'internal'), AiAdviceFailure.unexpected),
    (
      DioException(
        requestOptions: RequestOptions(),
        type: DioExceptionType.connectionError,
      ),
      AiAdviceFailure.connectionFailed,
    ),
  ];
  for (final (error, failure) in cases) {
    test(
      'maps ${error.response?.statusCode ?? error.type} to $failure',
      () async {
        repository.results.add(error);

        await controller.ask(taxpayerId: 't1', request: _request);

        expect(controller.status, AiAdviceStatus.failed);
        expect(controller.failure, failure);
      },
    );
  }

  test('rate limit keeps Retry-After seconds', () async {
    repository.results.add(_error(429, 'rate_limited', retryAfter: '12'));

    await controller.ask(taxpayerId: 't1', request: _request);

    expect(controller.retryAfterSeconds, 12);
  });

  test('can retry only retryable failures', () async {
    repository.results.add(_error(409, 'idempotency_conflict'));

    await controller.ask(taxpayerId: 't1', request: _request);

    expect(controller.canRetry, isFalse);
  });

  test('a double tap on accept sends the request once', () async {
    repository.results
      ..add(_error(403, 'consent_required'))
      ..add(_advice);
    await controller.ask(taxpayerId: 't1', request: _request);

    await Future.wait([
      controller.acceptConsentAndContinue(),
      controller.acceptConsentAndContinue(),
    ]);

    expect(repository.consents, ['v2']);
    expect(repository.keys, ['key-1', 'key-1']);
  });

  test('a stale answer never overwrites a newer question', () async {
    final slow = Completer<DeductibilityAdvice>();
    repository.pending = slow;
    final first = controller.ask(taxpayerId: 't1', request: _request);
    repository.pending = null;
    repository.results.add(_error(503, 'upstream_unavailable'));
    await controller.ask(taxpayerId: 't1', request: _request);

    slow.complete(_advice);
    await first;

    expect(controller.status, AiAdviceStatus.failed);
    expect(controller.result, isNull);
  });

  test('retrying a failed consent save shows the notice again', () async {
    repository
      ..results.add(_error(403, 'consent_required'))
      ..failConsent = true;
    await controller.ask(taxpayerId: 't1', request: _request);
    await controller.acceptConsentAndContinue();
    expect(controller.failure, AiAdviceFailure.consentSaveFailed);

    await controller.retry();

    expect(controller.status, AiAdviceStatus.needsConsent);
    expect(repository.keys, ['key-1']);
  });

  test(
    'quota exhaustion keeps the quota so the sheet can show the reset',
    () async {
      repository.quota = repository.quota.copyWith(
        upgradeRequired: false,
        resetsAt: DateTime.utc(2027, 1, 1, 6),
      );
      repository.results.add(_error(429, 'quota_exhausted'));

      await controller.ask(taxpayerId: 't1', request: _request);

      expect(controller.failure, AiAdviceFailure.quotaExhausted);
      expect(controller.quota?.resetsAt, DateTime.utc(2027, 1, 1, 6));
    },
  );
}
