// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

@JsonEnum()
enum AiQuotaPlan {
  @JsonValue('trial')
  trial('trial'),
  @JsonValue('paid')
  paid('paid'),

  /// Default value for all unparsed values, allows backward compatibility when adding new values on the backend.
  $unknown(null);

  const AiQuotaPlan(this.json);

  factory AiQuotaPlan.fromJson(String json) =>
      values.firstWhere((e) => e.json == json, orElse: () => $unknown);

  final String? json;

  @override
  String toString() => json?.toString() ?? super.toString();

  /// Returns all defined enum values excluding the $unknown value.
  static List<AiQuotaPlan> get $valuesDefined =>
      values.where((value) => value != $unknown).toList();
}
