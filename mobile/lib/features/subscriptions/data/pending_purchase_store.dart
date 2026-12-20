import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A purchase the store accepted that our server has not shown yet: whose
/// user, and the Idempotency-Key of its failed sync (`null` while the store
/// itself is pending).
typedef PendingPurchase = ({String userId, String? syncKey});

/// Where an unsynced purchase is kept on the device, so it is synced again
/// after the app is killed. Only our user id and a random key: neither is
/// a secret nor personal data beyond the id the app already keeps.
abstract interface class PendingPurchaseStore {
  /// The kept purchase, or `null`.
  Future<PendingPurchase?> read();

  /// Keeps [purchase].
  Future<void> write(PendingPurchase purchase);

  /// Forgets it (synced, or another session).
  Future<void> clear();
}

/// The preference key of the unsynced purchase.
const String pendingPurchaseKey = 'subscriptions_pending_purchase';

/// [PendingPurchaseStore] over the platform preferences.
class PreferencesPendingPurchaseStore implements PendingPurchaseStore {
  /// The store over [_preferences].
  new(this._preferences);

  final SharedPreferencesAsync _preferences;

  @override
  Future<PendingPurchase?> read() async {
    final raw = await _preferences.getString(pendingPurchaseKey);
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, Object?>) return null;
      final (userId, syncKey) = (json['user_id'], json['sync_key']);
      if (userId is! String || (syncKey != null && syncKey is! String)) {
        return null;
      }
      return (userId: userId, syncKey: syncKey as String?);
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> write(PendingPurchase purchase) => _preferences.setString(
    pendingPurchaseKey,
    jsonEncode({'user_id': purchase.userId, 'sync_key': purchase.syncKey}),
  );

  @override
  Future<void> clear() => _preferences.remove(pendingPurchaseKey);
}

/// A [PendingPurchaseStore] held in memory (tests).
class InMemoryPendingPurchaseStore implements PendingPurchaseStore {
  /// The kept purchase.
  PendingPurchase? saved;

  @override
  Future<PendingPurchase?> read() async => saved;

  @override
  Future<void> write(PendingPurchase purchase) async => saved = purchase;

  @override
  Future<void> clear() async => saved = null;
}

/// The device's unsynced-purchase store. Tests override it.
final pendingPurchaseStoreProvider = Provider<PendingPurchaseStore>(
  (ref) => PreferencesPendingPurchaseStore(SharedPreferencesAsync()),
  name: 'pendingPurchaseStoreProvider',
);
