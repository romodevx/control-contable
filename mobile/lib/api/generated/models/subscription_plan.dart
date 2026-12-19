// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

import 'subscription_period.dart';
import 'subscription_state.dart';
import 'subscription_store.dart';

part 'subscription_plan.freezed.dart';
part 'subscription_plan.g.dart';

/// RevenueCat plan state, including ended plans so the app can explain why access ended.
/// A named component avoids inline enum name collisions in the Dart generator (ADR-0003).
///
@Freezed()
abstract class SubscriptionPlan with _$SubscriptionPlan {
  const factory SubscriptionPlan({
    @JsonKey(name: 'product_id') required String productId,
    @JsonKey(includeIfNull: true) required SubscriptionPeriod? period,
    required SubscriptionStore store,
    required SubscriptionState state,

    /// Access end instant, including store grace.
    @JsonKey(name: 'expires_at') required DateTime expiresAt,
    @JsonKey(name: 'will_renew') required bool willRenew,
    @JsonKey(includeIfNull: true, name: 'management_url')
    required String? managementUrl,

    /// True for a sandbox / App Review purchase.
    required bool sandbox,
  }) = _SubscriptionPlan;

  factory SubscriptionPlan.fromJson(Map<String, Object?> json) =>
      _$SubscriptionPlanFromJson(json);
}
