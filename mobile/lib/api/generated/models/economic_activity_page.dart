// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

import 'economic_activity.dart';

part 'economic_activity_page.freezed.dart';
part 'economic_activity_page.g.dart';

@Freezed()
abstract class EconomicActivityPage with _$EconomicActivityPage {
  const factory EconomicActivityPage({
    required List<EconomicActivity> items,
    @JsonKey(includeIfNull: true, name: 'next_cursor')
    required String? nextCursor,
  }) = _EconomicActivityPage;

  factory EconomicActivityPage.fromJson(Map<String, Object?> json) =>
      _$EconomicActivityPageFromJson(json);
}
