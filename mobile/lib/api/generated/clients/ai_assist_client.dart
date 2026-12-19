// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import '../models/ai_consent_request.dart';
import '../models/ai_quota.dart';
import '../models/deductibility_advice.dart';
import '../models/deductibility_advice_request.dart';
import '../models/document_draft.dart';
import '../models/economic_activity_suggestion_request.dart';
import '../models/economic_activity_suggestions.dart';
import '../models/uuid.dart';

part 'ai_assist_client.g.dart';

@RestApi()
abstract class AiAssistClient {
  factory AiAssistClient(Dio dio, {String? baseUrl}) = _AiAssistClient;

  /// Suggest SAT economic activities from a description.
  ///
  /// Requires AI consent to the current notice and both `module_activity` and `module_aiassist` ON. This taxpayer-independent operation is available before onboarding creates a taxpayer. The 3–300 character description is processed in memory, never stored or logged, and sent only to Haiku 5.5 after consent. The response contains one to three suggestions; the user must confirm a choice. Calls count against the shared daily billed-call cap and per-minute limit, with no separate success quota. An idempotency key is required.
  ///
  /// [idempotencyKey] - Opaque client-generated key reused for a retry of this request.
  @POST('/v1/economic-activity-suggestions')
  Future<EconomicActivitySuggestions> suggestEconomicActivities({
    @Header('Idempotency-Key') required String idempotencyKey,
    @Body() required EconomicActivitySuggestionRequest body,
  });

  /// Extract a draft from an invoice document.
  ///
  /// Requires `module_aiassist`; when the flag is OFF (including when either dependency is OFF) or the taxpayer is not owned by the caller, answers 404. Send exactly one `file`; the server detects its type from the content, regardless of the declared part media type: JPEG or PNG up to 5 MB; PDF up to 5 MB and 3 pages; XML up to 1 MB. Documents are processed in memory by this service and not stored on our servers; the provider may retain inputs for a limited period. XML parsing is deterministic and consumes no AI quota. AI processing requires recorded consent. Successful AI scans consume quota; failures do not. Reuse an Idempotency-Key for retries.
  ///
  /// [idempotencyKey] - Opaque client-generated key reused for a retry of this request.
  ///
  /// [file] - One image/jpeg or image/png (≤ 5 MB), application/pdf (≤ 5 MB, ≤ 3 pages), application/xml or text/xml (≤ 1 MB).
  @MultiPart()
  @POST('/v1/taxpayers/{taxpayerId}/document-extractions')
  Future<DocumentDraft> createDocumentExtraction({
    @Path('taxpayerId') required Uuid taxpayerId,
    @Header('Idempotency-Key') required String idempotencyKey,
    @Part(name: 'file') required File file,
  });

  /// Get rules-first deductibility advice.
  ///
  /// Requires `module_aiassist`; flag OFF or taxpayer not owned by caller answers 404. Rules determine the verdict and legal basis; AI may only map description to a catalog category. Advice uses the selected regime. With `category_code`, the request is rules-only: it uses no AI, needs no consent and consumes no quota. Without `category_code`, `description` is sent to the AI provider and current consent is required; only a successful classification consumes advice quota. Every provider call counts toward the billed daily and per-minute limits.
  ///
  /// [idempotencyKey] - Opaque client-generated key reused for a retry of this request.
  @POST('/v1/taxpayers/{taxpayerId}/deductibility-advice')
  Future<DeductibilityAdvice> getDeductibilityAdvice({
    @Path('taxpayerId') required Uuid taxpayerId,
    @Header('Idempotency-Key') required String idempotencyKey,
    @Body() required DeductibilityAdviceRequest body,
  });

  /// Get the current user's AI quota.
  ///
  /// Current scan and advice usage, plan and reset information.
  @GET('/v1/me/ai-quota')
  Future<AiQuota> getAiQuota();

  /// Withdraw consent to AI processing.
  ///
  /// Marks the caller's active AI consent as withdrawn. Repeating the request is safe.
  @DELETE('/v1/me/ai-consent')
  Future<void> withdrawAiConsent();

  /// Accept the current AI notice.
  ///
  /// Records consent for the current notice version. Repeating the same version is safe.
  @PUT('/v1/me/ai-consent')
  Future<void> acceptAiConsent({@Body() required AiConsentRequest body});
}
