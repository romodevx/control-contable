// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

import 'economic_activity_code.dart';

part 'economic_activity_suggestion.freezed.dart';
part 'economic_activity_suggestion.g.dart';

@Freezed()
abstract class EconomicActivitySuggestion with _$EconomicActivitySuggestion {
  const factory EconomicActivitySuggestion({
    required EconomicActivityCode code,
    @JsonKey(name: 'sat_description') required String satDescription,
    required String label,
    required num confidence,
  }) = _EconomicActivitySuggestion;

  factory EconomicActivitySuggestion.fromJson(Map<String, Object?> json) =>
      _$EconomicActivitySuggestionFromJson(json);
}
