import 'package:control_contable/api/generated/api_client.dart';
import 'package:control_contable/api/generated/models/access_level.dart';
import 'package:control_contable/api/generated/models/subscription_period.dart';
import 'package:control_contable/api/generated/models/subscription_state.dart';
import 'package:control_contable/api/generated/models/subscription_store.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/features/subscriptions/data/subscriptions_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/recording_adapter.dart';

/// The contract's `SubscriptionStatus` example shape: a monthly App Store
/// plan in its store grace period.
const Map<String, Object?> _status = {
  'access': {
    'access': 'pro',
    'trial_ends_at': null,
    'trial_days_left': null,
    'incomes_remaining': null,
    'expenses_remaining': null,
  },
  'plan': {
    'product_id': 'cc_pro_monthly',
    'period': 'monthly',
    'store': 'app_store',
    'state': 'grace_period',
    'expires_at': '2027-01-19T18:00:00Z',
    'will_renew': true,
    'management_url': 'https://apps.apple.com/account/subscriptions',
    'sandbox': false,
  },
  'synced_at': '2026-12-19T18:00:00Z',
};

void main() {
  late RecordingAdapter adapter;
  late ApiSubscriptionsRepository repository;

  setUp(() {
    adapter = RecordingAdapter(
      replies: {
        '/v1/subscription': (status: 200, body: _status),
        '/v1/subscription/sync': (status: 200, body: _status),
      },
    );
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost:3001'))
      ..httpClientAdapter = adapter;
    repository = ApiSubscriptionsRepository(ApiClient(dio).subscriptions);
  });

  test('getStatus reads the access and the plan', () async {
    final status = await repository.getStatus();

    expect(adapter.requests.single.method, 'GET');
    expect(status.access.access, AccessLevel.pro);
    expect(status.plan?.period, SubscriptionPeriod.monthly);
    expect(status.plan?.store, SubscriptionStore.appStore);
    expect(status.plan?.state, SubscriptionState.gracePeriod);
  });

  test('sync posts no body with the Idempotency-Key header', () async {
    await repository.sync(idempotencyKey: 'key-1');

    final request = adapter.requests.single;
    expect(request.method, 'POST');
    expect(request.uri.path, '/v1/subscription/sync');
    expect(request.headers['Idempotency-Key'], 'key-1');
    expect(request.data, isNull);
  });

  test('a 503 upstream_unavailable is an ApiUnexpected', () async {
    adapter.reply('/v1/subscription/sync', (
      status: 503,
      body: {
        'error': {'code': 'upstream_unavailable', 'message': 'RC down'},
      },
    ));

    expect(
      repository.sync(idempotencyKey: 'key-1'),
      throwsA(isA<ApiUnexpected>()),
    );
  });
}
