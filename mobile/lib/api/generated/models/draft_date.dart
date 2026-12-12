// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

part 'draft_date.freezed.dart';
part 'draft_date.g.dart';

@Freezed()
abstract class DraftDate with _$DraftDate {
  const factory DraftDate({
    @JsonKey(includeIfNull: true) required String? value,
    required num confidence,
  }) = _DraftDate;

  factory DraftDate.fromJson(Map<String, Object?> json) =>
      _$DraftDateFromJson(json);
}
