// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

part 'ai_consent_state.freezed.dart';
part 'ai_consent_state.g.dart';

@Freezed()
abstract class AiConsentState with _$AiConsentState {
  const factory AiConsentState({
    @JsonKey(name: 'current_version') required String currentVersion,

    /// True when the caller accepted current_version.
    required bool accepted,
  }) = _AiConsentState;

  factory AiConsentState.fromJson(Map<String, Object?> json) =>
      _$AiConsentStateFromJson(json);
}
