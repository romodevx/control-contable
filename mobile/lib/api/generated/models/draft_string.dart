// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

part 'draft_string.freezed.dart';
part 'draft_string.g.dart';

@Freezed()
abstract class DraftString with _$DraftString {
  const factory DraftString({
    @JsonKey(includeIfNull: true) required String? value,
    required num confidence,
  }) = _DraftString;

  factory DraftString.fromJson(Map<String, Object?> json) =>
      _$DraftStringFromJson(json);
}
