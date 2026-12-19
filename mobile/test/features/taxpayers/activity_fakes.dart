import 'dart:async';
import 'dart:io';

import 'package:control_contable/api/generated/models/access_level.dart';
import 'package:control_contable/api/generated/models/ai_consent_state.dart';
import 'package:control_contable/api/generated/models/ai_quota.dart';
import 'package:control_contable/api/generated/models/ai_quota_counter.dart';
import 'package:control_contable/api/generated/models/deductibility_advice.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_request.dart';
import 'package:control_contable/api/generated/models/document_draft.dart';
import 'package:control_contable/api/generated/models/economic_activity.dart';
import 'package:control_contable/api/generated/models/economic_activity_page.dart';
import 'package:control_contable/api/generated/models/economic_activity_suggestion.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:control_contable/features/taxpayers/application/activity_timer.dart';
import 'package:control_contable/features/taxpayers/data/economic_activity_repository.dart';
import 'package:dio/dio.dart';

/// SAT activities of the catalog the fakes answer (synthetic rows).
const EconomicActivity webDesign = EconomicActivity(
  code: '621',
  description: 'Servicios de diseño de sitios web',
  group: 'Servicios',
  subgroup: 'Profesionales',
);

/// See [webDesign].
const EconomicActivity graphicDesign = EconomicActivity(
  code: '622',
  description: 'Servicios de diseño gráfico',
  group: 'Servicios',
  subgroup: 'Profesionales',
);

/// See [webDesign].
const EconomicActivity bakery = EconomicActivity(
  code: '311',
  description: 'Elaboración de pan y pasteles',
  group: 'Industria',
  subgroup: 'Alimentos',
);

/// The second page's cursor of the fake catalog.
const String secondPageCursor = 'cursor-2';

/// The AI suggestions the fake answers by default.
const List<EconomicActivitySuggestion> twoSuggestions = [
  EconomicActivitySuggestion(
    code: '622',
    satDescription: 'Servicios de diseño gráfico',
    label: 'Diseño de marca',
    confidence: 0.91,
  ),
  EconomicActivitySuggestion(
    code: '621',
    satDescription: 'Servicios de diseño de sitios web',
    label: 'Sitios web',
    confidence: 0.6,
  ),
];

/// One recorded catalog search.
typedef SearchCall = ({String query, String? cursor, int limit});

/// One recorded suggestion request.
typedef SuggestCall = ({String description, String idempotencyKey});

/// The catalog and the suggestions, scripted. The catalog answers
/// [webDesign] and [graphicDesign] on the first page (with a cursor) and
/// [bakery] on the second, filtered by the query.
class FakeEconomicActivityRepository implements EconomicActivityRepository {
  /// Every search, in order.
  final List<SearchCall> searches = [];

  /// Every suggestion request, in order.
  final List<SuggestCall> suggests = [];

  /// Thrown by the next searches, one each, before answering again.
  final List<Exception> searchFailures = [];

  /// Thrown by the next suggestion requests, one each.
  final List<Exception> suggestFailures = [];

  /// What a suggestion request answers.
  List<EconomicActivitySuggestion> suggestions = twoSuggestions;

  /// Held open while set: a suggestion stays in flight until completed.
  Completer<void>? suggestGate;

  @override
  Future<EconomicActivityPage> search({
    required String query,
    String? cursor,
    int limit = 20,
  }) async {
    searches.add((query: query, cursor: cursor, limit: limit));
    if (searchFailures.isNotEmpty) throw searchFailures.removeAt(0);
    final page = cursor == null ? [webDesign, graphicDesign] : [bakery];
    final needle = query.toLowerCase();
    return EconomicActivityPage(
      items: [
        for (final activity in page)
          if (activity.description.toLowerCase().contains(needle)) activity,
      ],
      nextCursor: cursor == null && query.isEmpty ? secondPageCursor : null,
    );
  }

  @override
  Future<List<EconomicActivitySuggestion>> suggest({
    required String description,
    required String idempotencyKey,
  }) async {
    suggests.add((description: description, idempotencyKey: idempotencyKey));
    await suggestGate?.future;
    if (suggestFailures.isNotEmpty) throw suggestFailures.removeAt(0);
    return suggestions;
  }
}

/// The AI consent of the account, scripted ([accepted] or not).
class FakeConsentAiRepository implements AiAssistRepository {
  /// A fake whose consent is [accepted].
  new({this.accepted = true});

  /// Whether the account accepted the current notice.
  bool accepted;

  /// The notice versions accepted, in order.
  final List<String> acceptedVersions = [];

  /// Thrown by the next consent save, when set.
  Exception? acceptFailure;

  /// Thrown by the next quota read, when set.
  Exception? quotaFailure;

  /// How many times the quota (and consent) was read.
  int quotaReads = 0;

  @override
  Future<AiQuota> getQuota() async {
    quotaReads++;
    if (quotaFailure case final failure?) {
      quotaFailure = null;
      throw failure;
    }
    return AiQuota(
      scans: const AiQuotaCounter(used: 0, limit: 10),
      advice: const AiQuotaCounter(used: 0, limit: 10),
      accessLevel: AccessLevel.trial,
      resetsAt: null,
      upgradeRequired: false,
      consent: AiConsentState(currentVersion: 'v3', accepted: accepted),
    );
  }

  @override
  Future<void> acceptConsent(String version) async {
    if (acceptFailure case final failure?) {
      acceptFailure = null;
      throw failure;
    }
    acceptedVersions.add(version);
    accepted = true;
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
  }) => throw UnimplementedError();
}

/// A `DioException` with the API's error envelope.
DioException apiError(
  int status, {
  String code = 'validation_failed',
  List<Map<String, String>> details = const [],
  String? retryAfter,
}) => DioException(
  requestOptions: RequestOptions(),
  response: Response<Object?>(
    requestOptions: RequestOptions(),
    statusCode: status,
    data: {
      'error': {
        'code': code,
        'message': 'rejected',
        'request_id': 'req_test',
        if (details.isNotEmpty) 'details': details,
      },
    },
    headers: Headers.fromMap({
      if (retryAfter != null) 'Retry-After': [retryAfter],
    }),
  ),
);

/// A request that never reached the server.
DioException offlineError() => DioException(
  requestOptions: RequestOptions(),
  type: DioExceptionType.connectionError,
);

/// Timers a unit test fires by hand ([StartTimer] stand-in).
class FakeTimers {
  /// Every timer started, in order.
  final List<FakeTimer> started = [];

  /// The [StartTimer] to inject.
  StartTimer get start => (duration, callback) {
    final timer = FakeTimer(duration, callback);
    started.add(timer);
    return timer;
  };

  /// The timers still pending.
  List<FakeTimer> get pending => [
    for (final timer in started)
      if (timer.isActive) timer,
  ];

  /// Fires every pending timer.
  void fireAll() {
    for (final timer in pending) {
      timer.fire();
    }
  }
}

/// One hand-fired timer.
class FakeTimer implements Timer {
  /// A timer of [duration] that runs [_callback] when fired.
  new(this.duration, this._callback);

  /// How long it was started for.
  final Duration duration;
  final void Function() _callback;
  bool _active = true;

  /// Runs the callback once, if still active.
  void fire() {
    if (!_active) return;
    _active = false;
    _callback();
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => _active ? 0 : 1;
}
