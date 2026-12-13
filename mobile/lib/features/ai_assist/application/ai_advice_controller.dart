import 'dart:math';

import 'package:control_contable/api/generated/models/ai_quota.dart';
import 'package:control_contable/api/generated/models/deductibility_advice.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_request.dart';
import 'package:control_contable/features/ai_assist/application/ai_error.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Current phase of one "¿Es deducible?" request.
enum AiAdviceStatus {
  /// No request is active.
  idle,

  /// Waiting for the API.
  loading,

  /// Waiting for the user to accept the AI notice.
  needsConsent,

  /// Advice is ready.
  complete,

  /// The request failed.
  failed,
}

/// A localizable failure of a deductibility advice request.
enum AiAdviceFailure {
  /// The service did not save the user's consent.
  consentSaveFailed,

  /// The account has used its advice quota.
  quotaExhausted,

  /// The account has used its advice quota and may upgrade.
  quotaExhaustedUpgrade,

  /// The user is rate limited.
  rateLimited,

  /// The service or the AI provider is temporarily unavailable.
  serviceUnavailable,

  /// The same request was already processed (409); ask again for a new one.
  alreadyProcessed,

  /// The form facts were rejected (regime, category, date or amount).
  invalidRequest,

  /// The service could not be reached.
  connectionFailed,

  /// Anything else.
  unexpected,
}

/// Holds the consent, request, retry and result state of one advice sheet.
class AiAdviceController extends ChangeNotifier {
  /// Creates a controller with an injectable id factory for deterministic
  /// tests.
  new({required this.repository, String Function()? newId})
    : _newId = newId ?? _uuidV4;

  /// API used for consent and advice.
  final AiAssistRepository repository;
  final String Function() _newId;

  /// The current request state.
  AiAdviceStatus status = AiAdviceStatus.idle;

  /// Advice when the request succeeds.
  DeductibilityAdvice? result;

  /// Failure code for the latest error.
  AiAdviceFailure? failure;

  /// Seconds from a numeric Retry-After header, when rate limited.
  int? retryAfterSeconds;

  /// The quota read after a `quota_exhausted` answer, for the reset copy.
  AiQuota? quota;

  String? _key;
  String? _taxpayerId;
  DeductibilityAdviceRequest? _request;
  String? _consentVersion;
  bool _disposed = false;
  bool _accepting = false;
  int _generation = 0;

  /// Whether retrying the failed request with the same key makes sense.
  bool get canRetry =>
      status == AiAdviceStatus.failed &&
      switch (failure) {
        AiAdviceFailure.rateLimited ||
        AiAdviceFailure.serviceUnavailable ||
        AiAdviceFailure.connectionFailed ||
        AiAdviceFailure.consentSaveFailed ||
        AiAdviceFailure.unexpected => true,
        _ => false,
      };

  /// Asks for advice on [request] with a fresh idempotency key.
  Future<void> ask({
    required String taxpayerId,
    required DeductibilityAdviceRequest request,
  }) async {
    if (_disposed) return;
    _taxpayerId = taxpayerId;
    _request = request;
    _key = _newId();
    _generation++;
    result = null;
    await _send();
  }

  /// Records the current notice version and resends the pending request.
  Future<void> acceptConsentAndContinue() async {
    if (_disposed || _accepting || status != AiAdviceStatus.needsConsent) {
      return;
    }
    _accepting = true;
    try {
      final version =
          _consentVersion ??
          (await repository.getQuota()).consent.currentVersion;
      await repository.acceptConsent(version);
    } on Object {
      _fail(AiAdviceFailure.consentSaveFailed);
      return;
    } finally {
      _accepting = false;
    }
    await _send();
  }

  /// Leaves the notice without sending the description.
  void cancelConsent() {
    if (_disposed || status != AiAdviceStatus.needsConsent) return;
    status = AiAdviceStatus.idle;
    _notify();
  }

  /// Resends the failed request with the same idempotency key; a failed
  /// consent save shows the notice again instead.
  Future<void> retry() async {
    if (_disposed || !canRetry) return;
    if (failure == AiAdviceFailure.consentSaveFailed) {
      status = AiAdviceStatus.needsConsent;
      failure = null;
      _notify();
      return;
    }
    await _send();
  }

  Future<void> _send() async {
    final key = _key;
    final taxpayerId = _taxpayerId;
    final request = _request;
    if (key == null || taxpayerId == null || request == null) return;
    final generation = _generation;
    status = AiAdviceStatus.loading;
    failure = null;
    retryAfterSeconds = null;
    _notify();
    try {
      final advice = await repository.advise(
        taxpayerId: taxpayerId,
        idempotencyKey: key,
        request: request,
      );
      if (_disposed || generation != _generation) return;
      result = advice;
      status = AiAdviceStatus.complete;
      _notify();
    } on DioException catch (error) {
      if (_disposed || generation != _generation) return;
      await _handle(error);
    } on Object {
      if (generation != _generation) return;
      _fail(AiAdviceFailure.unexpected);
    }
  }

  Future<void> _handle(DioException error) async {
    final statusCode = error.response?.statusCode;
    final code = aiErrorCode(error);
    if (statusCode == 403 && code == 'consent_required') {
      await _askConsent();
      return;
    }
    if (statusCode == 429 && code == 'rate_limited') {
      _fail(
        AiAdviceFailure.rateLimited,
        retryAfterSeconds:
            aiRetryAfterSeconds(error) ?? aiDefaultRetryAfterSeconds,
      );
      return;
    }
    if (statusCode == 429 && code == 'quota_exhausted') {
      _fail(await _quotaFailure());
      return;
    }
    _fail(switch (statusCode) {
      409 => AiAdviceFailure.alreadyProcessed,
      400 || 422 => AiAdviceFailure.invalidRequest,
      503 => AiAdviceFailure.serviceUnavailable,
      _ when isAiConnectionError(error) => AiAdviceFailure.connectionFailed,
      _ => AiAdviceFailure.unexpected,
    });
  }

  Future<void> _askConsent() async {
    try {
      _consentVersion = (await repository.getQuota()).consent.currentVersion;
    } on Object {
      _consentVersion = null;
    }
    if (_disposed) return;
    status = AiAdviceStatus.needsConsent;
    _notify();
  }

  Future<AiAdviceFailure> _quotaFailure() async {
    try {
      final quota = this.quota = await repository.getQuota();
      return quota.upgradeRequired
          ? AiAdviceFailure.quotaExhaustedUpgrade
          : AiAdviceFailure.quotaExhausted;
    } on Object {
      return AiAdviceFailure.quotaExhausted;
    }
  }

  void _fail(AiAdviceFailure failure, {int? retryAfterSeconds}) {
    if (_disposed) return;
    status = AiAdviceStatus.failed;
    this.failure = failure;
    this.retryAfterSeconds = retryAfterSeconds;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  static String _uuidV4() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }
}
