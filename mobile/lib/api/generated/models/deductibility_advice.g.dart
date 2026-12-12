// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'deductibility_advice.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_DeductibilityAdvice _$DeductibilityAdviceFromJson(Map<String, dynamic> json) =>
    _DeductibilityAdvice(
      verdict: DeductibilityAdviceVerdict.fromJson(json['verdict'] as String),
      reasons: (json['reasons'] as List<dynamic>)
          .map((e) => e as String)
          .toList(),
      legalBasis: json['legal_basis'] as String,
      conditions: (json['conditions'] as List<dynamic>)
          .map((e) => e as String)
          .toList(),
      legend: json['legend'] as String,
      source: DeductibilityAdviceSource.fromJson(json['source'] as String),
      suggestedCategoryCode: json['suggested_category_code'] as String?,
      quota: AiQuotaState.fromJson(json['quota'] as Map<String, dynamic>),
    );

Map<String, dynamic> _$DeductibilityAdviceToJson(
  _DeductibilityAdvice instance,
) => <String, dynamic>{
  'verdict': _$DeductibilityAdviceVerdictEnumMap[instance.verdict]!,
  'reasons': instance.reasons,
  'legal_basis': instance.legalBasis,
  'conditions': instance.conditions,
  'legend': instance.legend,
  'source': _$DeductibilityAdviceSourceEnumMap[instance.source]!,
  'suggested_category_code': instance.suggestedCategoryCode,
  'quota': instance.quota,
};

const _$DeductibilityAdviceVerdictEnumMap = {
  DeductibilityAdviceVerdict.deducible: 'deducible',
  DeductibilityAdviceVerdict.parcial: 'parcial',
  DeductibilityAdviceVerdict.noDeducible: 'no_deducible',
  DeductibilityAdviceVerdict.incierto: 'incierto',
  DeductibilityAdviceVerdict.$unknown: r'$unknown',
};

const _$DeductibilityAdviceSourceEnumMap = {
  DeductibilityAdviceSource.rules: 'rules',
  DeductibilityAdviceSource.rulesAi: 'rules_ai',
  DeductibilityAdviceSource.$unknown: r'$unknown',
};
