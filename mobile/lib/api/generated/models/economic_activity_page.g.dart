// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'economic_activity_page.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_EconomicActivityPage _$EconomicActivityPageFromJson(
  Map<String, dynamic> json,
) => _EconomicActivityPage(
  items: (json['items'] as List<dynamic>)
      .map((e) => EconomicActivity.fromJson(e as Map<String, dynamic>))
      .toList(),
  nextCursor: json['next_cursor'] as String?,
);

Map<String, dynamic> _$EconomicActivityPageToJson(
  _EconomicActivityPage instance,
) => <String, dynamic>{
  'items': instance.items,
  'next_cursor': instance.nextCursor,
};
