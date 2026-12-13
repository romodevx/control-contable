import 'dart:io';

import 'package:control_contable/api/generated/api_client.dart';
import 'package:control_contable/api/generated/models/ai_consent_request.dart';
import 'package:control_contable/api/generated/models/ai_quota.dart';
import 'package:control_contable/api/generated/models/deductibility_advice.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_request.dart';
import 'package:control_contable/api/generated/models/document_draft.dart';
import 'package:control_contable/core/network/api_client_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// AI quota, consent, and document extraction operations.
abstract interface class AiAssistRepository {
  /// Reads the current scan quota and consent status.
  Future<AiQuota> getQuota();

  /// Records acceptance of the active privacy notice version.
  Future<void> acceptConsent(String version);

  /// Uploads a document with a key retained for idempotent retries.
  Future<DocumentDraft> upload({
    required File file,
    required String idempotencyKey,
    required String taxpayerId,
  });

  /// Asks whether an expense is deductible, with a key kept for retries.
  Future<DeductibilityAdvice> advise({
    required String taxpayerId,
    required String idempotencyKey,
    required DeductibilityAdviceRequest request,
  });
}

/// Adapter for the generated AI Assist API client.
class ApiAiAssistRepository implements AiAssistRepository {
  /// Uses the app's generated API client.
  new(this._client);

  final ApiClient _client;

  @override
  Future<AiQuota> getQuota() => _client.aiAssist.getAiQuota();

  @override
  Future<void> acceptConsent(String version) => _client.aiAssist
      .acceptAiConsent(body: AiConsentRequest(version: version));

  @override
  Future<DocumentDraft> upload({
    required File file,
    required String idempotencyKey,
    required String taxpayerId,
  }) => _client.aiAssist.createDocumentExtraction(
    taxpayerId: taxpayerId,
    idempotencyKey: idempotencyKey,
    file: file,
  );

  @override
  Future<DeductibilityAdvice> advise({
    required String taxpayerId,
    required String idempotencyKey,
    required DeductibilityAdviceRequest request,
  }) => _client.aiAssist.getDeductibilityAdvice(
    taxpayerId: taxpayerId,
    idempotencyKey: idempotencyKey,
    body: request,
  );
}

/// Repository used by the AI-assisted document capture feature.
final aiAssistRepositoryProvider = Provider<AiAssistRepository>(
  (ref) => ApiAiAssistRepository(ref.watch(apiClientProvider)),
);
