import 'package:control_contable/api/generated/models/subscription_status.dart';
import 'package:control_contable/features/subscriptions/data/subscriptions_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The caller's access and store plan (`GET /v1/subscription`), read while
/// a screen shows it. A failed load is not retried automatically.
final FutureProvider<SubscriptionStatus> subscriptionStatusProvider =
    FutureProvider.autoDispose<SubscriptionStatus>(
      (ref) => ref.watch(subscriptionsRepositoryProvider).getStatus(),
      name: 'subscriptionStatusProvider',
      retry: _noAutomaticRetry,
    );

Duration? _noAutomaticRetry(int retryCount, Object error) => null;
