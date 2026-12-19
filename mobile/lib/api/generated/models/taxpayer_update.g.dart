// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'taxpayer_update.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_TaxpayerUpdate _$TaxpayerUpdateFromJson(Map<String, dynamic> json) =>
    _TaxpayerUpdate(
      displayName: json['display_name'] as String?,
      rfc: json['rfc'] as RfcInput?,
      economicActivity: json['economic_activity'] == null
          ? null
          : EconomicActivitySelection.fromJson(
              json['economic_activity'] as Map<String, dynamic>,
            ),
    );

Map<String, dynamic> _$TaxpayerUpdateToJson(_TaxpayerUpdate instance) =>
    <String, dynamic>{
      'display_name': ?instance.displayName,
      'rfc': ?instance.rfc,
      'economic_activity': ?instance.economicActivity,
    };
