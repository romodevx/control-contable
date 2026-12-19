// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'economic_activity.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_EconomicActivity _$EconomicActivityFromJson(Map<String, dynamic> json) =>
    _EconomicActivity(
      code: json['code'] as EconomicActivityCode,
      description: json['description'] as String,
      group: json['group'] as String,
      subgroup: json['subgroup'] as String,
    );

Map<String, dynamic> _$EconomicActivityToJson(_EconomicActivity instance) =>
    <String, dynamic>{
      'code': instance.code,
      'description': instance.description,
      'group': instance.group,
      'subgroup': instance.subgroup,
    };
