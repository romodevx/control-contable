// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

import 'ai_quota_state.dart';
import 'deductibility_advice_source.dart';
import 'deductibility_advice_verdict.dart';

part 'deductibility_advice.freezed.dart';
part 'deductibility_advice.g.dart';

@Freezed()
abstract class DeductibilityAdvice with _$DeductibilityAdvice {
  const factory DeductibilityAdvice({
    required DeductibilityAdviceVerdict verdict,
    required List<String> reasons,
    @JsonKey(name: 'legal_basis') required String legalBasis,
    required List<String> conditions,
    required String legend,
    required DeductibilityAdviceSource source,
    @JsonKey(includeIfNull: true, name: 'suggested_category_code')
    required String? suggestedCategoryCode,
    required AiQuotaState quota,
  }) = _DeductibilityAdvice;

  factory DeductibilityAdvice.fromJson(Map<String, Object?> json) =>
      _$DeductibilityAdviceFromJson(json);
}
