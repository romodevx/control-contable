import 'dart:async';

import 'package:control_contable/api/generated/models/economic_activity_suggestion.dart';
import 'package:control_contable/features/ai_assist/application/ai_error.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:control_contable/features/taxpayers/application/activity_timer.dart';
import 'package:control_contable/features/taxpayers/data/economic_activity_repository.dart';
import 'package:control_contable/features/taxpayers/domain/activity_text.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// `details[].code` of a description no catalog activity matches; any
/// other `400` is about the description itself (`invisible_characters`,
/// or `invalid_description` as the LG-2.4 review names it).
const String _noMatch = 'no_match';

/// Where "Sugerir con IA" is.
enum ActivitySuggestionStatus {
  /// Nothing asked, or the notice was declined.
  idle,

  /// Checking the consent or waiting for the suggestions.
  loading,

  /// The AI notice must be accepted before the description is sent.
  needsConsent,

  /// The suggestions are shown.
  complete,

  /// The request failed ([ActivitySuggestionController.failure]).
  failed,
}

/// Why a suggestion request failed, in the terms the step shows.
enum ActivitySuggestionFailure {
  /// Fewer than 3 characters described: nothing was sent.
  tooShort,

  /// `400 no_match`: describe it differently.
  noMatch,

  /// `400` on the description itself (invisible characters).
  invalidDescription,

  /// `409`: the key was already used; ask again.
  alreadyProcessed,

  /// `429 rate_limited`: wait the `Retry-After`.
  rateLimited,

  /// `429 quota_exhausted`: the shared AI cap is spent until the wait.
  quotaExhausted,

  /// The consent could not be saved.
  consentSaveFailed,

  /// `503`: the AI provider is down; the catalog still works.
  serviceUnavailable,

  /// The server could not be reached.
  connectionFailed,

  /// Anything else.
  unexpected,
}

/// "Sugerir con IA" of the Giro step (LG-2.5, ADR-0017): the description
/// goes out on one line, only after the AI notice was accepted, once per
/// user action with a fresh Idempotency-Key. The description is held in
/// memory only for the request.
class ActivitySuggestionController extends ChangeNotifier {
  /// A controller over [repository] and the consent of [ai]; `newId`
  /// makes each Idempotency-Key, `startTimer` the wait after a `429`.
  new({
    required this.repository,
    required this.ai,
    required this._newId,
    this._startTimer = Timer.new,
  });

  /// The suggestion endpoint.
  final EconomicActivityRepository repository;

  /// The consent (read and accepted here, as for the scan and the advice).
  final AiAssistRepository ai;

  final String Function() _newId;
  final StartTimer _startTimer;

  /// Where the request is.
  ActivitySuggestionStatus status = ActivitySuggestionStatus.idle;

  /// Why the last request failed.
  ActivitySuggestionFailure? failure;

  /// The 1–3 suggestions of the last answer.
  List<EconomicActivitySuggestion> suggestions = const [];

  /// The wait a `429` asked for.
  Duration? retryAfter;

  String? _description;
  String? _consentVersion;
  Timer? _cooldown;
  int _generation = 0;
  bool _disposed = false;

  /// Whether a `429` wait is still running (the action stays off).
  bool get coolingDown => _cooldown?.isActive ?? false;

  /// Suggests activities for [rawDescription] (one user action).
  Future<void> suggest(String rawDescription) async {
    if (_disposed || coolingDown) return;
    final description = clampCodePoints(
      singleLine(rawDescription),
      activityDescriptionMaxLength,
    );
    final generation = ++_generation;
    suggestions = const [];
    if (description.runes.length < activityDescriptionMinLength) {
      return _fail(ActivitySuggestionFailure.tooShort);
    }
    _description = description;
    _loading();
    final bool consented;
    try {
      final consent = (await ai.getQuota()).consent;
      _consentVersion = consent.currentVersion;
      consented = consent.accepted;
    } on DioException catch (error) {
      if (generation == _generation) _handle(error);
      return;
    } on Object {
      if (generation == _generation) {
        _fail(ActivitySuggestionFailure.unexpected);
      }
      return;
    }
    if (generation != _generation || _disposed) return;
    if (!consented) return _askConsent();
    await _send(generation);
  }

  /// Records the current notice version, then sends the description.
  Future<void> acceptConsentAndContinue() async {
    if (_disposed || status != ActivitySuggestionStatus.needsConsent) return;
    final generation = _generation;
    _loading();
    try {
      final version =
          _consentVersion ?? (await ai.getQuota()).consent.currentVersion;
      await ai.acceptConsent(version);
    } on Object {
      if (generation == _generation) {
        _fail(ActivitySuggestionFailure.consentSaveFailed);
      }
      return;
    }
    if (generation != _generation) return;
    await _send(generation);
  }

  /// Leaves the notice: nothing is sent.
  void cancelConsent() {
    if (_disposed || status != ActivitySuggestionStatus.needsConsent) return;
    _description = null;
    status = ActivitySuggestionStatus.idle;
    _notify();
  }

  Future<void> _send(int generation) async {
    final description = _description;
    if (description == null) return;
    try {
      final answer = await repository.suggest(
        description: description,
        idempotencyKey: _newId(),
      );
      _description = null;
      if (generation != _generation || _disposed) return;
      suggestions = answer;
      status = ActivitySuggestionStatus.complete;
      failure = null;
      _notify();
    } on DioException catch (error) {
      // A 403 consent_required keeps the description: accepting the notice
      // sends it again (with a new key); cancelling clears it.
      if (!_asksConsent(error)) _description = null;
      if (generation == _generation) _handle(error);
    } on Object {
      _description = null;
      if (generation == _generation) {
        _fail(ActivitySuggestionFailure.unexpected);
      }
    }
  }

  static bool _asksConsent(DioException error) =>
      error.response?.statusCode == 403 &&
      aiErrorCode(error) == 'consent_required';

  void _handle(DioException error) {
    if (_disposed) return;
    final code = aiErrorCode(error);
    switch (error.response?.statusCode) {
      case _ when _asksConsent(error):
        _askConsent();
      case 429:
        _waitAndFail(
          code == 'quota_exhausted'
              ? ActivitySuggestionFailure.quotaExhausted
              : ActivitySuggestionFailure.rateLimited,
          Duration(
            seconds: aiRetryAfterSeconds(error) ?? aiDefaultRetryAfterSeconds,
          ),
        );
      case 400:
        _fail(
          _detailCodes(error.response?.data).contains(_noMatch)
              ? ActivitySuggestionFailure.noMatch
              : ActivitySuggestionFailure.invalidDescription,
        );
      case 409:
        _fail(ActivitySuggestionFailure.alreadyProcessed);
      case 503:
        _fail(ActivitySuggestionFailure.serviceUnavailable);
      case _ when isAiConnectionError(error):
        _fail(ActivitySuggestionFailure.connectionFailed);
      default:
        _fail(ActivitySuggestionFailure.unexpected);
    }
  }

  static Set<String> _detailCodes(Object? data) {
    if (data is! Map) return const {};
    final envelope = data['error'];
    final details = envelope is Map ? envelope['details'] : null;
    if (details is! List) return const {};
    return {
      for (final detail in details)
        if (detail is Map && detail['code'] is String) detail['code'] as String,
    };
  }

  void _askConsent() {
    if (_disposed) return;
    status = ActivitySuggestionStatus.needsConsent;
    failure = null;
    _notify();
  }

  void _loading() {
    status = ActivitySuggestionStatus.loading;
    failure = null;
    retryAfter = null;
    _notify();
  }

  void _waitAndFail(ActivitySuggestionFailure reason, Duration wait) {
    _cooldown?.cancel();
    _cooldown = _startTimer(wait, _notify);
    retryAfter = wait;
    _fail(reason, keepWait: true);
  }

  void _fail(ActivitySuggestionFailure reason, {bool keepWait = false}) {
    if (_disposed) return;
    status = ActivitySuggestionStatus.failed;
    failure = reason;
    if (!keepWait) retryAfter = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _cooldown?.cancel();
    super.dispose();
  }
}
