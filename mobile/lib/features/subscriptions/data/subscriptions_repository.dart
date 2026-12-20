import 'package:control_contable/api/generated/clients/subscriptions_client.dart';
import 'package:control_contable/api/generated/models/subscription_status.dart';
import 'package:control_contable/core/network/api_client_provider.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The caller's subscription on our server (`module_subscriptions`). Every
/// method throws an `ApiFailure` when the server refuses or cannot be
/// reached. Access comes only from here, never from the store SDK (T12).
abstract interface class SubscriptionsRepository {
  /// The access and the plan (`GET /v1/subscription`).
  Future<SubscriptionStatus> getStatus();

  /// Pulls the store's state into the server (`POST /v1/subscription/sync`)
  /// after a purchase or a restore. The same [idempotencyKey] within 24 h
  /// returns the stored status (a retry); a new one reads the store again.
  /// RevenueCat down is a `503`, an `ApiUnexpected`.
  Future<SubscriptionStatus> sync({required String idempotencyKey});
}

/// [SubscriptionsRepository] over the generated subscriptions client.
class ApiSubscriptionsRepository implements SubscriptionsRepository {
  /// The repository on [_client].
  new(this._client);

  final SubscriptionsClient _client;

  @override
  Future<SubscriptionStatus> getStatus() => guardApi(_client.getSubscription);

  @override
  Future<SubscriptionStatus> sync({required String idempotencyKey}) =>
      guardApi(() => _client.syncSubscription(idempotencyKey: idempotencyKey));
}

/// The subscription operations. Tests override it with a fake.
final subscriptionsRepositoryProvider = Provider<SubscriptionsRepository>(
  (ref) =>
      ApiSubscriptionsRepository(ref.watch(apiClientProvider).subscriptions),
  name: 'subscriptionsRepositoryProvider',
);
