import 'dart:convert';

import 'package:control_contable/core/purchases/fake_purchases_gateway.dart';
import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/core/purchases/rcfake_purchases_gateway.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/recording_adapter.dart';

const String _ana = '7a1f0c62-1b1e-4c1d-9a55-0f1e2d3c4b5a';

void main() {
  late RecordingAdapter adapter;
  late FakePurchasesGateway store;
  late RcFakePurchasesGateway gateway;

  setUp(() {
    adapter = RecordingAdapter(
      replies: {'/_fake/purchase': (status: 201, body: null)},
    );
    store = FakePurchasesGateway();
    gateway = RcFakePurchasesGateway(
      store: store,
      dio: Dio(BaseOptions(baseUrl: 'http://localhost:8081'))
        ..httpClientAdapter = adapter,
      platform: StorePlatform.playStore,
      now: () => DateTime.utc(2026, 12, 19, 18),
    );
  });

  test(
    'a store success records the purchase in rcfake for this user',
    () async {
      await gateway.configure(appUserId: _ana);
      final yearly = FakePurchasesGateway.sampleOffering.packages.last;

      expect(await gateway.purchase(yearly), const PurchaseSucceeded());

      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.uri.toString(), 'http://localhost:8081/_fake/purchase');
      expect(jsonDecode(jsonEncode(request.data)), {
        'customer_id': _ana,
        'product_id': 'cc_pro_yearly',
        'entitlement_lookup_key': 'pro',
        'store': 'play_store',
        'environment': 'SANDBOX',
        'ends_at': '2027-12-19T18:00:00.000Z',
      });
    },
  );

  test('a cancelled store sheet records nothing', () async {
    store.purchaseOutcome = const PurchaseCancelled();
    await gateway.configure(appUserId: _ana);

    final outcome = await gateway.purchase(
      FakePurchasesGateway.sampleOffering.packages.first,
    );

    expect(outcome, const PurchaseCancelled());
    expect(adapter.requests, isEmpty);
  });

  test('rcfake unreachable: a network failure', () async {
    adapter.reply(
      '/_fake/purchase',
      DioException.connectionError(
        requestOptions: RequestOptions(),
        reason: 'refused',
      ),
    );
    await gateway.configure(appUserId: _ana);

    final outcome = await gateway.purchase(
      FakePurchasesGateway.sampleOffering.packages.first,
    );

    expect(outcome, const PurchaseFailed(PurchaseFailure.network));
  });

  test(
    'offering, identity and restore come from the in-memory store',
    () async {
      await gateway.configure(appUserId: _ana);
      await gateway.logIn('other');

      expect(
        await gateway.currentOffering(),
        FakePurchasesGateway.sampleOffering,
      );
      expect(await gateway.restore(), const PurchaseSucceeded());
      expect(store.calls, [
        'configure:$_ana',
        'logIn:other',
        'currentOffering',
        'restore',
      ]);
    },
  );
}
