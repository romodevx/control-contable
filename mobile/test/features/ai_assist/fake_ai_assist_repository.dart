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
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';

/// Records advice requests and answers a rules-only "deducible".
class FakeAiAssistRepository implements AiAssistRepository {
  /// Every advice request, in order.
  final adviceRequests = <DeductibilityAdviceRequest>[];

  /// Thrown by [advise] instead of answering, when set.
  Exception? adviceFailure;

  @override
  Future<AiQuota> getQuota() async => const AiQuota(
    scans: AiQuotaCounter(used: 0, limit: 10),
    advice: AiQuotaCounter(used: 0, limit: 10),
    accessLevel: AccessLevel.trial,
    resetsAt: null,
    upgradeRequired: false,
    consent: AiConsentState(currentVersion: 'v2', accepted: true),
  );

  @override
  Future<void> acceptConsent(String version) async {}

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
    adviceRequests.add(request);
    if (adviceFailure case final failure?) throw failure;
    return DeductibilityAdvice(
      verdict: DeductibilityAdviceVerdict.deducible,
      reasons: const ['Razón'],
      legalBasis: 'LISR 103',
      conditions: const [],
      legend: 'Leyenda',
      source: DeductibilityAdviceSource.rules,
      suggestedCategoryCode: request.categoryCode,
      quota: const AiQuotaState(
        used: 0,
        limit: 10,
        resetsAt: null,
        upgradeRequired: false,
      ),
    );
  }
}
