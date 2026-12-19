// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'document_draft.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_DocumentDraft _$DocumentDraftFromJson(Map<String, dynamic> json) =>
    _DocumentDraft(
      source: DocumentDraftSource.fromJson(json['source'] as String),
      direction: DocumentDraftDirection.fromJson(json['direction'] as String),
      fields: DocumentDraftFields.fromJson(
        json['fields'] as Map<String, dynamic>,
      ),
      suggestedCategoryCode: json['suggested_category_code'] as String?,
      warnings: (json['warnings'] as List<dynamic>)
          .map((e) => DocumentDraftWarning.fromJson(e as Map<String, dynamic>))
          .toList(),
      quota: AiQuotaState.fromJson(json['quota'] as Map<String, dynamic>),
    );

Map<String, dynamic> _$DocumentDraftToJson(_DocumentDraft instance) =>
    <String, dynamic>{
      'source': _$DocumentDraftSourceEnumMap[instance.source]!,
      'direction': _$DocumentDraftDirectionEnumMap[instance.direction]!,
      'fields': instance.fields,
      'suggested_category_code': instance.suggestedCategoryCode,
      'warnings': instance.warnings,
      'quota': instance.quota,
    };

const _$DocumentDraftSourceEnumMap = {
  DocumentDraftSource.xml: 'xml',
  DocumentDraftSource.ai: 'ai',
  DocumentDraftSource.$unknown: r'$unknown',
};

const _$DocumentDraftDirectionEnumMap = {
  DocumentDraftDirection.income: 'income',
  DocumentDraftDirection.expense: 'expense',
  DocumentDraftDirection.unknown: 'unknown',
  DocumentDraftDirection.$unknown: r'$unknown',
};
