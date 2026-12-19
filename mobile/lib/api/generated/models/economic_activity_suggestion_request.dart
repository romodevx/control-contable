// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

part 'economic_activity_suggestion_request.freezed.dart';
part 'economic_activity_suggestion_request.g.dart';

@Freezed()
abstract class EconomicActivitySuggestionRequest
    with _$EconomicActivitySuggestionRequest {
  const factory EconomicActivitySuggestionRequest({
    /// Temporary giro description; trimmed and NFC-normalized. Control, format (including zero-width or bidi controls), line and paragraph separators answer `400 validation_failed` with field code `invisible_characters`. Processed in memory and never stored or logged.
    required String description,
  }) = _EconomicActivitySuggestionRequest;

  factory EconomicActivitySuggestionRequest.fromJson(
    Map<String, Object?> json,
  ) => _$EconomicActivitySuggestionRequestFromJson(json);
}
