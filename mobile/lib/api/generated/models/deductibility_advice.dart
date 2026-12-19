// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

import 'activity_link.dart';
import 'ai_quota_state.dart';
import 'deductibility_advice_source.dart';
import 'deductibility_advice_verdict.dart';
import 'legal_citation.dart';

part 'deductibility_advice.freezed.dart';
part 'deductibility_advice.g.dart';

@Freezed()
abstract class DeductibilityAdvice with _$DeductibilityAdvice {
  const factory DeductibilityAdvice({
    required DeductibilityAdviceVerdict verdict,
    required List<String> reasons,
    @JsonKey(name: 'legal_basis')
    @Deprecated('This is marked as deprecated')
    required String legalBasis,
    required List<String> conditions,
    required String legend,
    required DeductibilityAdviceSource source,
    @JsonKey(includeIfNull: true, name: 'suggested_category_code')
    required String? suggestedCategoryCode,
    required AiQuotaState quota,

    /// Optional, verified legal citations. The server renders these from its selected corpus version.
    @JsonKey(includeIfNull: false) List<LegalCitation>? citations,

    /// Immutable legal corpus version used for this answer, or null when none is active.
    @JsonKey(includeIfNull: false, name: 'corpus_version')
    String? corpusVersion,

    /// Whether the expense appears related to the taxpayer's activity; this can only downgrade a verdict.
    @JsonKey(includeIfNull: false, name: 'activity_link')
    ActivityLink? activityLink,
  }) = _DeductibilityAdvice;

  factory DeductibilityAdvice.fromJson(Map<String, Object?> json) =>
      _$DeductibilityAdviceFromJson(json);
}
