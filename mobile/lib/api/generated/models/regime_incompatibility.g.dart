// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'regime_incompatibility.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_RegimeIncompatibility _$RegimeIncompatibilityFromJson(
  Map<String, dynamic> json,
) => _RegimeIncompatibility(
  code: json['code'] as RegimeCode,
  reason: json['reason'] as String,
);

Map<String, dynamic> _$RegimeIncompatibilityToJson(
  _RegimeIncompatibility instance,
) => <String, dynamic>{'code': instance.code, 'reason': instance.reason};
