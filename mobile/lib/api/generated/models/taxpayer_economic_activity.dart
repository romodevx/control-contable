// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

import 'economic_activity_code.dart';
import 'taxpayer_economic_activity_source.dart';

part 'taxpayer_economic_activity.freezed.dart';
part 'taxpayer_economic_activity.g.dart';

@Freezed()
abstract class TaxpayerEconomicActivity with _$TaxpayerEconomicActivity {
  const factory TaxpayerEconomicActivity({
    required EconomicActivityCode code,
    @JsonKey(name: 'sat_description') required String satDescription,
    required String label,
    required TaxpayerEconomicActivitySource source,
    @JsonKey(name: 'confirmed_at') required DateTime confirmedAt,
  }) = _TaxpayerEconomicActivity;

  factory TaxpayerEconomicActivity.fromJson(Map<String, Object?> json) =>
      _$TaxpayerEconomicActivityFromJson(json);
}
