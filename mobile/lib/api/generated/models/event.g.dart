// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'event.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_Event _$EventFromJson(Map<String, dynamic> json) => _Event(
  id: json['id'] as String,
  type: json['type'] as String,
  eventTimestampMs: (json['event_timestamp_ms'] as num).toInt(),
  appUserId: json['app_user_id'] as String?,
  originalAppUserId: json['original_app_user_id'] as String?,
  aliases: (json['aliases'] as List<dynamic>?)
      ?.map((e) => e as String)
      .toList(),
  transferredFrom: (json['transferred_from'] as List<dynamic>?)
      ?.map((e) => e as String)
      .toList(),
  transferredTo: (json['transferred_to'] as List<dynamic>?)
      ?.map((e) => e as String)
      .toList(),
  productId: json['product_id'] as String?,
  entitlementIds: (json['entitlement_ids'] as List<dynamic>?)
      ?.map((e) => e as String)
      .toList(),
  environment: json['environment'] == null
      ? null
      : Environment.fromJson(json['environment'] as String),
  store: json['store'] as String?,
  periodType: json['period_type'] as String?,
  cancelReason: json['cancel_reason'] as String?,
  expirationReason: json['expiration_reason'] as String?,
  expirationAtMs: (json['expiration_at_ms'] as num?)?.toInt(),
  purchasedAtMs: (json['purchased_at_ms'] as num?)?.toInt(),
  gracePeriodExpirationAtMs: (json['grace_period_expiration_at_ms'] as num?)
      ?.toInt(),
);

Map<String, dynamic> _$EventToJson(_Event instance) => <String, dynamic>{
  'id': instance.id,
  'type': instance.type,
  'event_timestamp_ms': instance.eventTimestampMs,
  'app_user_id': ?instance.appUserId,
  'original_app_user_id': ?instance.originalAppUserId,
  'aliases': ?instance.aliases,
  'transferred_from': ?instance.transferredFrom,
  'transferred_to': ?instance.transferredTo,
  'product_id': ?instance.productId,
  'entitlement_ids': ?instance.entitlementIds,
  'environment': ?_$EnvironmentEnumMap[instance.environment],
  'store': ?instance.store,
  'period_type': ?instance.periodType,
  'cancel_reason': ?instance.cancelReason,
  'expiration_reason': ?instance.expirationReason,
  'expiration_at_ms': ?instance.expirationAtMs,
  'purchased_at_ms': ?instance.purchasedAtMs,
  'grace_period_expiration_at_ms': ?instance.gracePeriodExpirationAtMs,
};

const _$EnvironmentEnumMap = {
  Environment.sandbox: 'SANDBOX',
  Environment.production: 'PRODUCTION',
  Environment.$unknown: r'$unknown',
};
