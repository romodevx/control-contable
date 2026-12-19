import 'package:control_contable/core/purchases/purchases_gateway.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Keeps the store SDK on the signed-in user (ADR-0019 D12): configured
/// once with our user UUID, `logIn` when another account signs in, never
/// anonymous. Signing out does not log the SDK out (that would make it
/// anonymous); the next account switches it.
class PurchasesIdentity {
  /// The identity of [_gateway].
  new(this._gateway);

  final PurchasesGateway _gateway;
  String? _current;

  /// Points the SDK at [userId] before any store call: O(1), a no-op when
  /// it already is.
  Future<void> ensureUser(String userId) async {
    if (userId.isEmpty) {
      throw ArgumentError.value(userId, 'userId', 'must not be empty');
    }
    if (_current == userId) return;
    if (_current == null) {
      await _gateway.configure(appUserId: userId);
    } else {
      await _gateway.logIn(userId);
    }
    _current = userId;
  }
}

/// The app's [PurchasesIdentity] on [purchasesGatewayProvider].
final purchasesIdentityProvider = Provider<PurchasesIdentity>(
  (ref) => PurchasesIdentity(ref.watch(purchasesGatewayProvider)),
  name: 'purchasesIdentityProvider',
);
