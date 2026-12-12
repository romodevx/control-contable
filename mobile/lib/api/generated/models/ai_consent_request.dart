// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

part 'ai_consent_request.freezed.dart';
part 'ai_consent_request.g.dart';

@Freezed()
abstract class AiConsentRequest with _$AiConsentRequest {
  const factory AiConsentRequest({
    /// Opaque notice identifier checked against the configured current version; clients do not author it.
    required String version,
  }) = _AiConsentRequest;

  factory AiConsentRequest.fromJson(Map<String, Object?> json) =>
      _$AiConsentRequestFromJson(json);
}
