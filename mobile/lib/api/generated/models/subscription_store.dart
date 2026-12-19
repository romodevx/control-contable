// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

/// Append-only; clients may display a generic store label for an unknown value.
@JsonEnum()
enum SubscriptionStore {
  @JsonValue('app_store')
  appStore('app_store'),
  @JsonValue('play_store')
  playStore('play_store'),

  /// Default value for all unparsed values, allows backward compatibility when adding new values on the backend.
  $unknown(null);

  const SubscriptionStore(this.json);

  factory SubscriptionStore.fromJson(String json) =>
      values.firstWhere((e) => e.json == json, orElse: () => $unknown);

  final String? json;

  @override
  String toString() => json?.toString() ?? super.toString();

  /// Returns all defined enum values excluding the $unknown value.
  static List<SubscriptionStore> get $valuesDefined =>
      values.where((value) => value != $unknown).toList();
}
