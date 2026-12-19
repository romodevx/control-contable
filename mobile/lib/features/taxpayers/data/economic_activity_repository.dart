import 'package:control_contable/api/generated/api_client.dart';
import 'package:control_contable/api/generated/models/economic_activity_page.dart';
import 'package:control_contable/api/generated/models/economic_activity_suggestion.dart';
import 'package:control_contable/api/generated/models/economic_activity_suggestion_request.dart';
import 'package:control_contable/core/network/api_client_provider.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The SAT economic-activity catalog and the AI suggestions of the giro
/// (LG-2.5, ADR-0017). Both need `module_activity`; suggestions also need
/// `module_aiassist` and the AI consent.
abstract interface class EconomicActivityRepository {
  /// One page of the catalog matching [query] (`GET /v1/economic-activities`;
  /// an empty query lists it all). Throws an `ApiFailure`.
  Future<EconomicActivityPage> search({
    required String query,
    String? cursor,
    int limit,
  });

  /// One to three activities for [description]
  /// (`POST /v1/economic-activity-suggestions`), sent once with
  /// [idempotencyKey]. Throws the `DioException` (the AI error codes are
  /// read from it, as for the scan and the advice).
  Future<List<EconomicActivitySuggestion>> suggest({
    required String description,
    required String idempotencyKey,
  });
}

/// [EconomicActivityRepository] over the generated clients.
class ApiEconomicActivityRepository implements EconomicActivityRepository {
  /// The repository on [_client].
  new(this._client);

  final ApiClient _client;

  @override
  Future<EconomicActivityPage> search({
    required String query,
    String? cursor,
    int limit = 20,
  }) => guardApi(
    () => _client.taxpayers.listEconomicActivities(
      q: query.isEmpty ? null : query,
      cursor: cursor,
      limit: limit,
    ),
  );

  @override
  Future<List<EconomicActivitySuggestion>> suggest({
    required String description,
    required String idempotencyKey,
  }) async {
    final answer = await _client.aiAssist.suggestEconomicActivities(
      idempotencyKey: idempotencyKey,
      body: EconomicActivitySuggestionRequest(description: description),
    );
    return answer.suggestions;
  }
}

/// See [EconomicActivityRepository]. Tests override it with a fake.
final economicActivityRepositoryProvider = Provider<EconomicActivityRepository>(
  (ref) => ApiEconomicActivityRepository(ref.watch(apiClientProvider)),
  name: 'economicActivityRepositoryProvider',
);
