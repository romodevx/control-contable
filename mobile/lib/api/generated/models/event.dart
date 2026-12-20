// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

import 'environment.dart';

part 'event.freezed.dart';
part 'event.g.dart';

@Freezed()
abstract class Event with _$Event {
  const factory Event({
    required String id,
    required String type,
    @JsonKey(name: 'event_timestamp_ms') required int eventTimestampMs,
    @JsonKey(includeIfNull: false, name: 'app_user_id') String? appUserId,
    @JsonKey(includeIfNull: false, name: 'original_app_user_id')
    String? originalAppUserId,
    @JsonKey(includeIfNull: false) List<String>? aliases,
    @JsonKey(includeIfNull: false, name: 'transferred_from')
    List<String>? transferredFrom,
    @JsonKey(includeIfNull: false, name: 'transferred_to')
    List<String>? transferredTo,
    @JsonKey(includeIfNull: false, name: 'product_id') String? productId,
    @JsonKey(includeIfNull: false, name: 'entitlement_ids')
    List<String>? entitlementIds,
    @JsonKey(includeIfNull: false) Environment? environment,
    @JsonKey(includeIfNull: false) String? store,
    @JsonKey(includeIfNull: false, name: 'period_type') String? periodType,
    @JsonKey(includeIfNull: false, name: 'cancel_reason') String? cancelReason,
    @JsonKey(includeIfNull: false, name: 'expiration_reason')
    String? expirationReason,
    @JsonKey(includeIfNull: false, name: 'expiration_at_ms')
    int? expirationAtMs,
    @JsonKey(includeIfNull: false, name: 'purchased_at_ms') int? purchasedAtMs,
    @JsonKey(includeIfNull: false, name: 'grace_period_expiration_at_ms')
    int? gracePeriodExpirationAtMs,
  }) = _Event;

  factory Event.fromJson(Map<String, Object?> json) => _$EventFromJson(json);
}
