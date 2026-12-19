import 'dart:math';

import 'package:control_contable/api/generated/models/access_level.dart';
import 'package:control_contable/api/generated/models/subscription_status.dart';
import 'package:control_contable/core/access/read_only_access.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/core/purchases/purchases_gateway.dart';
import 'package:control_contable/core/purchases/purchases_identity.dart';
import 'package:control_contable/features/auth/application/profile.dart';
import 'package:control_contable/features/subscriptions/application/subscription_status.dart';
import 'package:control_contable/features/subscriptions/data/subscriptions_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where a purchase or restore is.
enum PurchaseStep {
  /// Nothing running: the actions are available.
  idle,

  /// The store sheet (or the store's restore) is open.
  inStore,

  /// Our server is pulling the store's state (`syncSubscription`).
  syncing,

  /// The store accepted a purchase it has not charged yet (Ask to Buy, a
  /// slow card): the plan activates when it does.
  pending,
}

/// What the person is told when a purchase or restore ends.
enum PurchaseNotice {
  /// The server confirms the plan: access is `pro` (or `comp`).
  activated,

  /// The store sheet was closed: nothing was charged.
  cancelled,

  /// The store could not be reached.
  storeOffline,

  /// Purchases are disabled on this device.
  notAllowed,

  /// This build has no store.
  storeUnavailable,

  /// Anything else failed.
  failed,
}

/// The state of the purchase flow: its [step], and the [notice] of the
/// last finished operation, numbered by [serial] so the same notice twice
/// is told twice.
@immutable
class PurchaseFlow {
  /// A flow at [step] with [notice].
  const new({this.step = PurchaseStep.idle, this.notice, this.serial = 0});

  /// Where it is.
  final PurchaseStep step;

  /// What to tell; `null` before any operation ended.
  final PurchaseNotice? notice;

  /// Increments with each notice.
  final int serial;

  /// Whether an operation is running (the actions are off).
  bool get busy => step == PurchaseStep.inStore || step == PurchaseStep.syncing;

  PurchaseFlow _at(PurchaseStep step) =>
      PurchaseFlow(step: step, notice: notice, serial: serial);

  PurchaseFlow _told(PurchaseNotice notice, {required PurchaseStep step}) =>
      PurchaseFlow(step: step, notice: notice, serial: serial + 1);
}

/// Makes Idempotency-Keys; tests override it.
final purchaseKeyFactoryProvider = Provider<String Function()>(
  (ref) => uuidV4,
  name: 'purchaseKeyFactoryProvider',
);

/// The purchase and restore flow (M7-5.3): the store sheet, then our
/// server's sync, then the app forgets what it knew about access. Access is
/// decided by the server's answer only, never by the store (T12).
class PurchaseController extends Notifier<PurchaseFlow> {
  @override
  PurchaseFlow build() => const PurchaseFlow();

  /// Buys [offer] in the store sheet, then syncs.
  Future<void> purchase(PlanOffer offer) =>
      _run((gateway) => gateway.purchase(offer));

  /// Restores the store account's purchases, then syncs.
  Future<void> restore() => _run((gateway) => gateway.restore());

  Future<void> _run(
    Future<PurchaseOutcome> Function(PurchasesGateway gateway) operation,
  ) async {
    if (state.busy) return;
    state = state._at(PurchaseStep.inStore);
    final PurchaseOutcome outcome;
    try {
      final userId = await ref.read(profileProvider.selectAsync((me) => me.id));
      if (!ref.mounted) return;
      await ref.read(purchasesIdentityProvider).ensureUser(userId);
      outcome = await operation(ref.read(purchasesGatewayProvider));
    } on Exception {
      if (ref.mounted) _tell(PurchaseNotice.failed);
      return;
    }
    if (!ref.mounted) return;
    switch (outcome) {
      case PurchaseSucceeded():
        await _sync();
      case PurchaseCancelled():
        _tell(PurchaseNotice.cancelled);
      case PurchasePending():
        state = state._at(PurchaseStep.pending);
      case PurchaseFailed(:final reason):
        _tell(_noticeOf(reason));
    }
  }

  Future<void> _sync() async {
    state = state._at(PurchaseStep.syncing);
    final SubscriptionStatus status;
    try {
      status = await ref
          .read(subscriptionsRepositoryProvider)
          .sync(idempotencyKey: ref.read(purchaseKeyFactoryProvider)());
    } on ApiFailure {
      if (ref.mounted) _tell(PurchaseNotice.failed);
      return;
    }
    if (!ref.mounted) return;
    _refreshAccess();
    _tell(
      _grantsAccess(status) ? PurchaseNotice.activated : PurchaseNotice.failed,
    );
  }

  /// Everything the app learned about access is stale now.
  void _refreshAccess() {
    ref
      ..invalidate(profileProvider)
      ..invalidate(subscriptionStatusProvider);
    ref.read(readOnlyAccessProvider.notifier).forget();
  }

  void _tell(PurchaseNotice notice) =>
      state = state._told(notice, step: PurchaseStep.idle);

  static bool _grantsAccess(SubscriptionStatus status) =>
      status.access.access == AccessLevel.pro ||
      status.access.access == AccessLevel.comp;

  static PurchaseNotice _noticeOf(PurchaseFailure reason) => switch (reason) {
    PurchaseFailure.network => PurchaseNotice.storeOffline,
    PurchaseFailure.notAllowed => PurchaseNotice.notAllowed,
    PurchaseFailure.storeUnavailable => PurchaseNotice.storeUnavailable,
    PurchaseFailure.unknown => PurchaseNotice.failed,
  };
}

/// The purchase flow of the open Planes screen.
final NotifierProvider<PurchaseController, PurchaseFlow>
purchaseControllerProvider =
    NotifierProvider.autoDispose<PurchaseController, PurchaseFlow>(
      PurchaseController.new,
      name: 'purchaseControllerProvider',
    );

/// A random (version 4) UUID from a secure source: an Idempotency-Key.
String uuidV4() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
      '${hex.substring(20)}';
}
