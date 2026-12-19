// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

import 'economic_activity_code.dart';

part 'economic_activity.freezed.dart';
part 'economic_activity.g.dart';

@Freezed()
abstract class EconomicActivity with _$EconomicActivity {
  const factory EconomicActivity({
    required EconomicActivityCode code,
    required String description,
    required String group,
    required String subgroup,
  }) = _EconomicActivity;

  factory EconomicActivity.fromJson(Map<String, Object?> json) =>
      _$EconomicActivityFromJson(json);
}
