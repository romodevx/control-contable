// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'taxpayer_economic_activity.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_TaxpayerEconomicActivity _$TaxpayerEconomicActivityFromJson(
  Map<String, dynamic> json,
) => _TaxpayerEconomicActivity(
  code: json['code'] as EconomicActivityCode,
  satDescription: json['sat_description'] as String,
  label: json['label'] as String,
  source: TaxpayerEconomicActivitySource.fromJson(json['source'] as String),
  confirmedAt: DateTime.parse(json['confirmed_at'] as String),
);

Map<String, dynamic> _$TaxpayerEconomicActivityToJson(
  _TaxpayerEconomicActivity instance,
) => <String, dynamic>{
  'code': instance.code,
  'sat_description': instance.satDescription,
  'label': instance.label,
  'source': _$TaxpayerEconomicActivitySourceEnumMap[instance.source]!,
  'confirmed_at': instance.confirmedAt.toIso8601String(),
};

const _$TaxpayerEconomicActivitySourceEnumMap = {
  TaxpayerEconomicActivitySource.manual: 'manual',
  TaxpayerEconomicActivitySource.ai: 'ai',
  TaxpayerEconomicActivitySource.csf: 'csf',
  TaxpayerEconomicActivitySource.$unknown: r'$unknown',
};
