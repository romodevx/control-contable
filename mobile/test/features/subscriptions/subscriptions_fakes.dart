import 'dart:async';

import 'package:control_contable/api/generated/models/access_level.dart';
import 'package:control_contable/api/generated/models/access_summary.dart';
import 'package:control_contable/api/generated/models/subscription_period.dart';
import 'package:control_contable/api/generated/models/subscription_plan.dart';
import 'package:control_contable/api/generated/models/subscription_state.dart';
import 'package:control_contable/api/generated/models/subscription_status.dart';
import 'package:control_contable/api/generated/models/subscription_store.dart';
import 'package:control_contable/features/subscriptions/data/subscriptions_repository.dart';

/// The access of a store plan.
const AccessSummary proAccess = AccessSummary(
  access: AccessLevel.pro,
  trialEndsAt: null,
  trialDaysLeft: null,
  incomesRemaining: null,
  expensesRemaining: null,
);

/// The access of a user whose trial ended.
const AccessSummary readOnlyAccess = AccessSummary(
  access: AccessLevel.readOnly,
  trialEndsAt: null,
  trialDaysLeft: null,
  incomesRemaining: null,
  expensesRemaining: null,
);

/// A store plan of [store] in [state], managed at [managementUrl].
SubscriptionPlan storePlan({
  SubscriptionStore store = SubscriptionStore.playStore,
  SubscriptionState state = SubscriptionState.active,
  String? managementUrl,
}) => SubscriptionPlan(
  productId: 'cc_pro_yearly',
  period: SubscriptionPeriod.yearly,
  store: store,
  state: state,
  expiresAt: DateTime.utc(2027, 12, 19, 18),
  willRenew: true,
  managementUrl: managementUrl,
  sandbox: false,
);

/// A status with [access] and [plan].
SubscriptionStatus subscriptionStatus({
  AccessSummary access = proAccess,
  SubscriptionPlan? plan,
}) => SubscriptionStatus(
  access: access,
  plan: plan,
  syncedAt: DateTime.utc(2026, 12, 19, 18),
);

/// A [SubscriptionsRepository] scripted per test: [status] answers both
/// calls; each sync's Idempotency-Key is recorded in [syncKeys]. An error
/// in [syncErrors] is thrown by the next sync (one per call, in order).
class FakeSubscriptionsRepository implements SubscriptionsRepository {
  SubscriptionStatus status = subscriptionStatus(access: readOnlyAccess);
  SubscriptionStatus? statusAfterSync;
  Exception? statusError;
  final List<Exception> syncErrors = [];
  final List<String> syncKeys = [];
  int statusCalls = 0;
  Completer<void>? syncGate;

  @override
  Future<SubscriptionStatus> getStatus() async {
    statusCalls++;
    if (statusError case final error?) throw error;
    return status;
  }

  @override
  Future<SubscriptionStatus> sync({required String idempotencyKey}) async {
    syncKeys.add(idempotencyKey);
    await syncGate?.future;
    if (syncErrors.isNotEmpty) throw syncErrors.removeAt(0);
    if (statusAfterSync case final next?) status = next;
    return status;
  }
}
