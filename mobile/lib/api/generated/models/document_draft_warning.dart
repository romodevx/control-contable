// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

import 'warning_code.dart';

part 'document_draft_warning.freezed.dart';
part 'document_draft_warning.g.dart';

@Freezed()
abstract class DocumentDraftWarning with _$DocumentDraftWarning {
  const factory DocumentDraftWarning({
    required WarningCode code,

    /// Safe to show; never contains an RFC.
    required String message,

    /// Same dotted naming as `FieldError.field`.
    @JsonKey(includeIfNull: false) String? field,
  }) = _DocumentDraftWarning;

  factory DocumentDraftWarning.fromJson(Map<String, Object?> json) =>
      _$DocumentDraftWarningFromJson(json);
}
