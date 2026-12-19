// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'taxpayer_iva_components.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_TaxpayerIvaComponents _$TaxpayerIvaComponentsFromJson(
  Map<String, dynamic> json,
) => _TaxpayerIvaComponents(
  chargedCollectedCents: (json['charged_collected_cents'] as num).toInt(),
  creditablePaidCents: (json['creditable_paid_cents'] as num).toInt(),
  withheldFromTaxpayerCents: (json['withheld_from_taxpayer_cents'] as num)
      .toInt(),
  definitiveExcludedCents: (json['definitive_excluded_cents'] as num).toInt(),
);

Map<String, dynamic> _$TaxpayerIvaComponentsToJson(
  _TaxpayerIvaComponents instance,
) => <String, dynamic>{
  'charged_collected_cents': instance.chargedCollectedCents,
  'creditable_paid_cents': instance.creditablePaidCents,
  'withheld_from_taxpayer_cents': instance.withheldFromTaxpayerCents,
  'definitive_excluded_cents': instance.definitiveExcludedCents,
};
