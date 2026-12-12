// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'ai_quota_counter.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_AiQuotaCounter _$AiQuotaCounterFromJson(Map<String, dynamic> json) =>
    _AiQuotaCounter(
      used: (json['used'] as num).toInt(),
      limit: (json['limit'] as num).toInt(),
    );

Map<String, dynamic> _$AiQuotaCounterToJson(_AiQuotaCounter instance) =>
    <String, dynamic>{'used': instance.used, 'limit': instance.limit};
