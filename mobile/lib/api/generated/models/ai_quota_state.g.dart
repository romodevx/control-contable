// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'ai_quota_state.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_AiQuotaState _$AiQuotaStateFromJson(Map<String, dynamic> json) =>
    _AiQuotaState(
      used: (json['used'] as num).toInt(),
      limit: (json['limit'] as num).toInt(),
      resetsAt: json['resets_at'] == null
          ? null
          : DateTime.parse(json['resets_at'] as String),
      upgradeRequired: json['upgrade_required'] as bool,
    );

Map<String, dynamic> _$AiQuotaStateToJson(_AiQuotaState instance) =>
    <String, dynamic>{
      'used': instance.used,
      'limit': instance.limit,
      'resets_at': instance.resetsAt?.toIso8601String(),
      'upgrade_required': instance.upgradeRequired,
    };
