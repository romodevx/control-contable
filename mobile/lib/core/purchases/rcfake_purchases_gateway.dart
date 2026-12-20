import 'package:control_contable/core/purchases/fake_purchases_gateway.dart';
import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/core/purchases/purchases_gateway.dart';
import 'package:control_contable/core/time/clock.dart';
import 'package:dio/dio.dart';

/// The RevenueCat entitlement every plan unlocks (its lookup key).
const String _entitlement = 'pro';

/// Dev only: the in-memory [store] whose successful purchases are also
/// recorded in `cmd/rcfake` (`POST /_fake/purchase`), so the local API's
/// `syncSubscription` reads them and grants `pro` end to end. `rcfake`
/// itself refuses to run outside `APP_ENV=dev`; this gateway is wired only
/// by `main_dev.dart` (`devPurchasesOverrides`).
class RcFakePurchasesGateway implements PurchasesGateway {
  /// The gateway over [store], posting through `dio` (rooted at rcfake).
  new({
    required this.store,
    required this._dio,
    required this._platform,
    required this._now,
  });

  /// The in-memory store: offering, identity, scripted outcomes.
  final FakePurchasesGateway store;

  final Dio _dio;
  final StorePlatform _platform;
  final Clock _now;

  @override
  Future<void> configure({required String appUserId}) =>
      store.configure(appUserId: appUserId);

  @override
  Future<void> logIn(String appUserId) => store.logIn(appUserId);

  @override
  Future<PlanOffering?> currentOffering() => store.currentOffering();

  @override
  Future<PurchaseOutcome> purchase(PlanOffer offer) async {
    final outcome = await store.purchase(offer);
    if (outcome is! PurchaseSucceeded) return outcome;
    try {
      await _dio.post<void>(
        '/_fake/purchase',
        data: {
          'customer_id': store.appUserId,
          'product_id': offer.productId,
          'entitlement_lookup_key': _entitlement,
          'store': _platform.wireName,
          'environment': 'SANDBOX',
          'ends_at': _endsAt(offer.period).toIso8601String(),
        },
      );
    } on DioException {
      return const PurchaseFailed(PurchaseFailure.network);
    }
    return outcome;
  }

  @override
  Future<PurchaseOutcome> restore() => store.restore();

  DateTime _endsAt(PlanPeriod period) {
    final now = _now().toUtc();
    return switch (period) {
      PlanPeriod.weekly => now.add(const Duration(days: 7)),
      PlanPeriod.monthly => DateTime.utc(
        now.year,
        now.month + 1,
        now.day,
        now.hour,
        now.minute,
      ),
      PlanPeriod.yearly => DateTime.utc(
        now.year + 1,
        now.month,
        now.day,
        now.hour,
        now.minute,
      ),
    };
  }
}
