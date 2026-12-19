// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'ai_consent_state.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_AiConsentState _$AiConsentStateFromJson(Map<String, dynamic> json) =>
    _AiConsentState(
      currentVersion: json['current_version'] as String,
      accepted: json['accepted'] as bool,
    );

Map<String, dynamic> _$AiConsentStateToJson(_AiConsentState instance) =>
    <String, dynamic>{
      'current_version': instance.currentVersion,
      'accepted': instance.accepted,
    };
