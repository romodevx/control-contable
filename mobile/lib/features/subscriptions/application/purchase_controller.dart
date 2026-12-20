import 'dart:async';
import 'dart:math';

import 'package:control_contable/api/generated/models/access_level.dart';
import 'package:control_contable/api/generated/models/subscription_status.dart';
import 'package:control_contable/core/access/read_only_access.dart';
import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/core/purchases/purchases_gateway.dart';
import 'package:control_contable/core/purchases/purchases_identity.dart';
import 'package:control_contable/core/session/session.dart';
import 'package:control_contable/features/auth/application/profile.dart';
import 'package:control_contable/features/subscriptions/application/subscription_status.dart';
import 'package:control_contable/features/subscriptions/data/pending_purchase_store.dart';
import 'package:control_contable/features/subscriptions/data/subscriptions_repository.dart';
import 'package:flutter/widgets.dart';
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
  /// slow card), or charged one our server does not show yet: the plan
  /// activates when it does. Each app resume syncs again.
  pending,

  /// The store charged (or restored) but the sync failed: a retry repeats
  /// it with the same Idempotency-Key.
  syncFailed,
}

/// What the person is told when a purchase or restore ends.
enum PurchaseNotice {
  /// The server confirms the plan: access is `pro` (or `comp`).
  activated,

  /// A restore found a plan the server confirms.
  restored,

  /// A restore completed but the server shows no plan for this account.
  nothingToRestore,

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

  /// Whether an operation is running (a progress shows).
  bool get busy => step == PurchaseStep.inStore || step == PurchaseStep.syncing;

  /// Whether a new purchase or restore may start: never over a running,
  /// pending or unsynced one.
  bool get canStart => step == PurchaseStep.idle;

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
///
/// Each sync attempt (a purchase or restore the store completed, a resume
/// while pending) gets one Idempotency-Key, reused when that sync is
/// retried, so a retry of a sync that did reach the server is answered
/// from its stored status. A new purchase or restore starts only from
/// [PurchaseStep.idle]: while one is pending or its sync failed, the only
/// way on is the retry (or a resume), so the key of a charged purchase is
/// never replaced.
///
/// Kept alive across Planes visits so a pending purchase is still synced
/// on resume, and kept on the device ([pendingPurchaseStoreProvider]) so it
/// is synced again when Planes opens after the app was killed. A session
/// change drops whatever is in flight (its results are ignored).
class PurchaseController extends Notifier<PurchaseFlow> {
  /// The key of the current sync attempt; `null` when there is none.
  String? _syncKey;

  /// The user of the current attempt.
  String? _userId;

  /// Whether the current attempt is a restore (its result reads so).
  bool _restoring = false;

  /// Bumped by every session change: an operation started under an older
  /// value is stale and its results are dropped.
  int _generation = 0;

  @override
  PurchaseFlow build() {
    final session = ref.watch(sessionProvider)..addListener(_reset);
    final lifecycle = AppLifecycleListener(onResume: _onResume);
    ref.onDispose(() {
      session.removeListener(_reset);
      lifecycle.dispose();
    });
    unawaited(Future.microtask(_recover));
    return const PurchaseFlow();
  }

  /// Buys [offer] in the store sheet, then syncs.
  Future<void> purchase(PlanOffer offer) =>
      _run((gateway) => gateway.purchase(offer), restoring: false);

  /// Restores the store account's purchases, then syncs.
  Future<void> restore() =>
      _run((gateway) => gateway.restore(), restoring: true);

  /// Repeats a failed sync with its Idempotency-Key.
  Future<void> retrySync() async {
    if (state.step != PurchaseStep.syncFailed) return;
    await _sync(_generation);
  }

  bool _stale(int generation) => !ref.mounted || generation != _generation;

  Future<void> _run(
    Future<PurchaseOutcome> Function(PurchasesGateway gateway) operation, {
    required bool restoring,
  }) async {
    if (state.step != PurchaseStep.idle) return;
    final generation = _generation;
    _restoring = restoring;
    state = state._at(PurchaseStep.inStore);
    final PurchaseOutcome outcome;
    try {
      final userId = await ref.read(profileProvider.selectAsync((me) => me.id));
      if (_stale(generation)) return;
      _userId = userId;
      await ref.read(purchasesIdentityProvider).ensureUser(userId);
      outcome = await operation(ref.read(purchasesGatewayProvider));
    } on Exception {
      if (!_stale(generation)) _tell(PurchaseNotice.failed);
      return;
    }
    if (_stale(generation)) return;
    switch (outcome) {
      case PurchaseSucceeded():
        await _syncNewAttempt(generation);
      case PurchaseCancelled():
        _tell(PurchaseNotice.cancelled);
      case PurchasePending():
        _keepPending();
      case PurchaseFailed(:final reason):
        _tell(_noticeOf(reason));
    }
  }

  /// A purchase kept on the device for this user (the app was killed while
  /// it was unsynced) is synced again: with its key after a failed sync, a
  /// new attempt while the store was pending.
  Future<void> _recover() async {
    final generation = _generation;
    try {
      final kept = await ref.read(pendingPurchaseStoreProvider).read();
      if (kept == null || _stale(generation)) return;
      final userId = await ref.read(profileProvider.selectAsync((me) => me.id));
      if (_stale(generation) || state.step != PurchaseStep.idle) return;
      if (kept.userId != userId) return;
      _userId = userId;
      _restoring = false;
      if (kept.syncKey case final key?) {
        _syncKey = key;
        await _sync(generation);
      } else {
        await _syncNewAttempt(generation);
      }
    } on Exception {
      // Nothing kept can be read: the webhook still delivers the purchase.
    }
  }

  /// A pending purchase may have been approved or charged meanwhile; a
  /// failed sync may go through now (same key).
  void _onResume() {
    switch (state.step) {
      case PurchaseStep.pending:
        unawaited(_syncNewAttempt(_generation));
      case PurchaseStep.syncFailed:
        unawaited(_sync(_generation));
      case PurchaseStep.idle || PurchaseStep.inStore || PurchaseStep.syncing:
        break;
    }
  }

  Future<void> _syncNewAttempt(int generation) {
    _syncKey = ref.read(purchaseKeyFactoryProvider)();
    return _sync(generation);
  }

  Future<void> _sync(int generation) async {
    final key = _syncKey;
    if (key == null || _stale(generation)) return;
    state = state._at(PurchaseStep.syncing);
    final SubscriptionStatus status;
    try {
      status = await ref
          .read(subscriptionsRepositoryProvider)
          .sync(idempotencyKey: key);
    } on Exception {
      if (_stale(generation)) return;
      state = state._at(PurchaseStep.syncFailed);
      _keep(syncKey: key);
      return;
    }
    if (_stale(generation)) return;
    _syncKey = null;
    _refreshAccess();
    final active = _grantsAccess(status);
    if (_restoring) {
      _tell(active ? PurchaseNotice.restored : PurchaseNotice.nothingToRestore);
    } else if (active) {
      _tell(PurchaseNotice.activated);
    } else {
      // The store charged; our server will see it (sync on resume, webhook).
      _keepPending();
    }
  }

  void _keepPending() {
    state = state._at(PurchaseStep.pending);
    _keep(syncKey: null);
  }

  /// Keeps the unsynced purchase on the device (best effort).
  void _keep({required String? syncKey}) {
    final userId = _userId;
    if (userId == null) return;
    unawaited(
      ref
          .read(pendingPurchaseStoreProvider)
          .write((userId: userId, syncKey: syncKey))
          .catchError((Object _) {}),
    );
  }

  /// Everything the app learned about access is stale now.
  void _refreshAccess() {
    ref
      ..invalidate(profileProvider)
      ..invalidate(subscriptionStatusProvider);
    ref.read(readOnlyAccessProvider.notifier).forget();
  }

  /// Another account (or none): nothing of this flow applies any more. The
  /// device keeps an unsynced purchase for its user's next session.
  void _reset() {
    _generation++;
    _syncKey = null;
    _userId = null;
    state = const PurchaseFlow();
  }

  /// Ends the operation with [notice]: nothing unsynced is left.
  void _tell(PurchaseNotice notice) {
    state = state._told(notice, step: PurchaseStep.idle);
    unawaited(
      ref.read(pendingPurchaseStoreProvider).clear().catchError((Object _) {}),
    );
  }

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

/// The app's purchase flow (see [PurchaseController]).
final NotifierProvider<PurchaseController, PurchaseFlow>
purchaseControllerProvider = NotifierProvider<PurchaseController, PurchaseFlow>(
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
