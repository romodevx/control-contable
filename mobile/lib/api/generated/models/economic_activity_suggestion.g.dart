// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'economic_activity_suggestion.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_EconomicActivitySuggestion _$EconomicActivitySuggestionFromJson(
  Map<String, dynamic> json,
) => _EconomicActivitySuggestion(
  code: json['code'] as EconomicActivityCode,
  satDescription: json['sat_description'] as String,
  label: json['label'] as String,
  confidence: json['confidence'] as num,
);

Map<String, dynamic> _$EconomicActivitySuggestionToJson(
  _EconomicActivitySuggestion instance,
) => <String, dynamic>{
  'code': instance.code,
  'sat_description': instance.satDescription,
  'label': instance.label,
  'confidence': instance.confidence,
};
