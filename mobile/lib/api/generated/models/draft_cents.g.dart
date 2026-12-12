// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'draft_cents.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_DraftCents _$DraftCentsFromJson(Map<String, dynamic> json) => _DraftCents(
  value: (json['value'] as num?)?.toInt(),
  confidence: json['confidence'] as num,
);

Map<String, dynamic> _$DraftCentsToJson(_DraftCents instance) =>
    <String, dynamic>{
      'value': instance.value,
      'confidence': instance.confidence,
    };
