// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

import 'ai_quota_state.dart';
import 'document_draft_direction.dart';
import 'document_draft_fields.dart';
import 'document_draft_source.dart';
import 'document_draft_warning.dart';

part 'document_draft.freezed.dart';
part 'document_draft.g.dart';

@Freezed()
abstract class DocumentDraft with _$DocumentDraft {
  const factory DocumentDraft({
    required DocumentDraftSource source,
    required DocumentDraftDirection direction,
    required DocumentDraftFields fields,
    @JsonKey(includeIfNull: true, name: 'suggested_category_code')
    required String? suggestedCategoryCode,
    required List<DocumentDraftWarning> warnings,
    required AiQuotaState quota,
  }) = _DocumentDraft;

  factory DocumentDraft.fromJson(Map<String, Object?> json) =>
      _$DocumentDraftFromJson(json);
}
