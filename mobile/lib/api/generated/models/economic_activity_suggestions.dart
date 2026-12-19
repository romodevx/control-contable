// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

import 'economic_activity_suggestion.dart';

part 'economic_activity_suggestions.freezed.dart';
part 'economic_activity_suggestions.g.dart';

@Freezed()
abstract class EconomicActivitySuggestions with _$EconomicActivitySuggestions {
  const factory EconomicActivitySuggestions({
    required List<EconomicActivitySuggestion> suggestions,
  }) = _EconomicActivitySuggestions;

  factory EconomicActivitySuggestions.fromJson(Map<String, Object?> json) =>
      _$EconomicActivitySuggestionsFromJson(json);
}
