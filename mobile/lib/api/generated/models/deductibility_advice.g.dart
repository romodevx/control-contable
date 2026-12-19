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
      citations: (json['citations'] as List<dynamic>?)
          ?.map((e) => LegalCitation.fromJson(e as Map<String, dynamic>))
          .toList(),
      corpusVersion: json['corpus_version'] as String?,
      activityLink: json['activity_link'] == null
          ? null
          : ActivityLink.fromJson(json['activity_link'] as String),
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
  'citations': ?instance.citations,
  'corpus_version': ?instance.corpusVersion,
  'activity_link': ?_$ActivityLinkEnumMap[instance.activityLink],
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

const _$ActivityLinkEnumMap = {
  ActivityLink.related: 'related',
  ActivityLink.unrelated: 'unrelated',
  ActivityLink.unclear: 'unclear',
  ActivityLink.notEvaluated: 'not_evaluated',
  ActivityLink.$unknown: r'$unknown',
};
