// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'taxpayer_create.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_TaxpayerCreate _$TaxpayerCreateFromJson(Map<String, dynamic> json) =>
    _TaxpayerCreate(
      personType: PersonType.fromJson(json['person_type'] as String),
      rfc: json['rfc'] as RfcInput,
      displayName: json['display_name'] as String,
      regimes: (json['regimes'] as List<dynamic>)
          .map((e) => TaxpayerRegimeCreate.fromJson(e as Map<String, dynamic>))
          .toList(),
      id: json['id'] as Uuid?,
      economicActivity: json['economic_activity'] == null
          ? null
          : EconomicActivitySelection.fromJson(
              json['economic_activity'] as Map<String, dynamic>,
            ),
    );

Map<String, dynamic> _$TaxpayerCreateToJson(_TaxpayerCreate instance) =>
    <String, dynamic>{
      'person_type': _$PersonTypeEnumMap[instance.personType]!,
      'rfc': instance.rfc,
      'display_name': instance.displayName,
      'regimes': instance.regimes,
      'id': ?instance.id,
      'economic_activity': ?instance.economicActivity,
    };

const _$PersonTypeEnumMap = {
  PersonType.fisica: 'fisica',
  PersonType.moral: 'moral',
  PersonType.$unknown: r'$unknown',
};
