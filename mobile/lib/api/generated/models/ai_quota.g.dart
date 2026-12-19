// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'ai_quota.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_AiQuota _$AiQuotaFromJson(Map<String, dynamic> json) => _AiQuota(
  scans: AiQuotaCounter.fromJson(json['scans'] as Map<String, dynamic>),
  advice: AiQuotaCounter.fromJson(json['advice'] as Map<String, dynamic>),
  accessLevel: AccessLevel.fromJson(json['access_level'] as String),
  resetsAt: json['resets_at'] == null
      ? null
      : DateTime.parse(json['resets_at'] as String),
  upgradeRequired: json['upgrade_required'] as bool,
  consent: AiConsentState.fromJson(json['consent'] as Map<String, dynamic>),
);

Map<String, dynamic> _$AiQuotaToJson(_AiQuota instance) => <String, dynamic>{
  'scans': instance.scans,
  'advice': instance.advice,
  'access_level': _$AccessLevelEnumMap[instance.accessLevel]!,
  'resets_at': instance.resetsAt?.toIso8601String(),
  'upgrade_required': instance.upgradeRequired,
  'consent': instance.consent,
};

const _$AccessLevelEnumMap = {
  AccessLevel.trial: 'trial',
  AccessLevel.pro: 'pro',
  AccessLevel.comp: 'comp',
  AccessLevel.readOnly: 'read_only',
  AccessLevel.$unknown: r'$unknown',
};
