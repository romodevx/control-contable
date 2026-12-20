import 'dart:async';

import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/core/purchases/purchases_gateway.dart';

/// An in-memory store (dev builds and tests): a scripted [offering] and
/// outcomes, every call recorded in [calls]. Like the real SDK it refuses
/// to work before [configure] (never an anonymous user).
class FakePurchasesGateway implements PurchasesGateway {
  /// A store offering [offering] ([sampleOffering] by default).
  new({PlanOffering? offering}) : offering = offering ?? sampleOffering;

  /// Monthly and yearly in MXN, the Planes artboard's prices.
  static const PlanOffering sampleOffering = PlanOffering([
    PlanOffer(
      id: r'$rc_monthly',
      productId: 'cc_pro_monthly',
      period: PlanPeriod.monthly,
      priceString: r'$299.00',
      priceMicros: 299000000,
      currencyCode: 'MXN',
    ),
    PlanOffer(
      id: r'$rc_annual',
      productId: 'cc_pro_yearly',
      period: PlanPeriod.yearly,
      priceString: r'$2,990.00',
      priceMicros: 2990000000,
      currencyCode: 'MXN',
    ),
  ]);

  /// What [currentOffering] answers; `null` for an empty offering.
  PlanOffering? offering;

  /// When set, [currentOffering] throws it.
  Exception? offeringError;

  /// Holds [currentOffering] open until completed (a loading state).
  Completer<void>? offeringGate;

  /// What [purchase] answers.
  PurchaseOutcome purchaseOutcome = const PurchaseSucceeded();

  /// What [restore] answers.
  PurchaseOutcome restoreOutcome = const PurchaseSucceeded();

  /// Holds [purchase] and [restore] open until completed (a busy state).
  Completer<void>? gate;

  /// Every call in order: `configure:<id>`, `logIn:<id>`, `currentOffering`,
  /// `purchase:<product>`, `restore`.
  final List<String> calls = [];

  /// The store user; `null` until [configure].
  String? appUserId;

  @override
  Future<void> configure({required String appUserId}) async {
    calls.add('configure:$appUserId');
    this.appUserId = appUserId;
  }

  @override
  Future<void> logIn(String appUserId) async {
    calls.add('logIn:$appUserId');
    this.appUserId = appUserId;
  }

  @override
  Future<PlanOffering?> currentOffering() async {
    _requireUser();
    calls.add('currentOffering');
    await offeringGate?.future;
    if (offeringError case final error?) throw error;
    return offering;
  }

  @override
  Future<PurchaseOutcome> purchase(PlanOffer offer) async {
    _requireUser();
    calls.add('purchase:${offer.productId}');
    await gate?.future;
    return purchaseOutcome;
  }

  @override
  Future<PurchaseOutcome> restore() async {
    _requireUser();
    calls.add('restore');
    await gate?.future;
    return restoreOutcome;
  }

  void _requireUser() {
    if (appUserId == null) {
      throw StateError('the store is used before configure (anonymous)');
    }
  }
}
