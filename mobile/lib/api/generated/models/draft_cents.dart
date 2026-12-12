// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

part 'draft_cents.freezed.dart';
part 'draft_cents.g.dart';

@Freezed()
abstract class DraftCents with _$DraftCents {
  const factory DraftCents({
    @JsonKey(includeIfNull: true) required int? value,
    required num confidence,
  }) = _DraftCents;

  factory DraftCents.fromJson(Map<String, Object?> json) =>
      _$DraftCentsFromJson(json);
}
