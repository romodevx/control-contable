// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

/// active and grace_period grant pro until expires_at; billing_retry, paused and expired do not. Append-only; clients map unknown values to expired.
@JsonEnum()
enum SubscriptionState {
  @JsonValue('active')
  active('active'),
  @JsonValue('grace_period')
  gracePeriod('grace_period'),
  @JsonValue('billing_retry')
  billingRetry('billing_retry'),
  @JsonValue('paused')
  paused('paused'),
  @JsonValue('expired')
  expired('expired'),

  /// Default value for all unparsed values, allows backward compatibility when adding new values on the backend.
  $unknown(null);

  const SubscriptionState(this.json);

  factory SubscriptionState.fromJson(String json) =>
      values.firstWhere((e) => e.json == json, orElse: () => $unknown);

  final String? json;

  @override
  String toString() => json?.toString() ?? super.toString();

  /// Returns all defined enum values excluding the $unknown value.
  static List<SubscriptionState> get $valuesDefined =>
      values.where((value) => value != $unknown).toList();
}
