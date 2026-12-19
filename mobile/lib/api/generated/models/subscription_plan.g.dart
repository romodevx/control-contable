// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'subscription_plan.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_SubscriptionPlan _$SubscriptionPlanFromJson(Map<String, dynamic> json) =>
    _SubscriptionPlan(
      productId: json['product_id'] as String,
      period: json['period'] == null
          ? null
          : SubscriptionPeriod.fromJson(json['period'] as String),
      store: SubscriptionStore.fromJson(json['store'] as String),
      state: SubscriptionState.fromJson(json['state'] as String),
      expiresAt: DateTime.parse(json['expires_at'] as String),
      willRenew: json['will_renew'] as bool,
      managementUrl: json['management_url'] as String?,
      sandbox: json['sandbox'] as bool,
    );

Map<String, dynamic> _$SubscriptionPlanToJson(_SubscriptionPlan instance) =>
    <String, dynamic>{
      'product_id': instance.productId,
      'period': _$SubscriptionPeriodEnumMap[instance.period],
      'store': _$SubscriptionStoreEnumMap[instance.store]!,
      'state': _$SubscriptionStateEnumMap[instance.state]!,
      'expires_at': instance.expiresAt.toIso8601String(),
      'will_renew': instance.willRenew,
      'management_url': instance.managementUrl,
      'sandbox': instance.sandbox,
    };

const _$SubscriptionPeriodEnumMap = {
  SubscriptionPeriod.weekly: 'weekly',
  SubscriptionPeriod.monthly: 'monthly',
  SubscriptionPeriod.yearly: 'yearly',
  SubscriptionPeriod.$unknown: r'$unknown',
};

const _$SubscriptionStoreEnumMap = {
  SubscriptionStore.appStore: 'app_store',
  SubscriptionStore.playStore: 'play_store',
  SubscriptionStore.$unknown: r'$unknown',
};

const _$SubscriptionStateEnumMap = {
  SubscriptionState.active: 'active',
  SubscriptionState.gracePeriod: 'grace_period',
  SubscriptionState.billingRetry: 'billing_retry',
  SubscriptionState.paused: 'paused',
  SubscriptionState.expired: 'expired',
  SubscriptionState.$unknown: r'$unknown',
};
