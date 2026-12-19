// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'economic_activity_suggestions.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_EconomicActivitySuggestions _$EconomicActivitySuggestionsFromJson(
  Map<String, dynamic> json,
) => _EconomicActivitySuggestions(
  suggestions: (json['suggestions'] as List<dynamic>)
      .map(
        (e) => EconomicActivitySuggestion.fromJson(e as Map<String, dynamic>),
      )
      .toList(),
);

Map<String, dynamic> _$EconomicActivitySuggestionsToJson(
  _EconomicActivitySuggestions instance,
) => <String, dynamic>{'suggestions': instance.suggestions};
