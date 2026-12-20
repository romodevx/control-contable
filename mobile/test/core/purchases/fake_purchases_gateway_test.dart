import 'package:control_contable/core/purchases/fake_purchases_gateway.dart';
import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/core/purchases/purchases_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

const String _ana = '7a1f0c62-1b1e-4c1d-9a55-0f1e2d3c4b5a';

void main() {
  group('FakePurchasesGateway', () {
    test('lists the sample offering: monthly and yearly in MXN', () async {
      final gateway = FakePurchasesGateway();
      await gateway.configure(appUserId: _ana);

      final offering = await gateway.currentOffering();

      expect(offering?.packages.map((p) => p.period), [
        PlanPeriod.monthly,
        PlanPeriod.yearly,
      ]);
      expect(offering?.packages.first.priceString, r'$299.00');
      expect(offering?.packages.first.currencyCode, 'MXN');
    });

    test('an offering error is thrown from currentOffering', () async {
      final gateway = FakePurchasesGateway()
        ..offeringError = const PurchasesException(PurchaseFailure.network);
      await gateway.configure(appUserId: _ana);

      expect(
        gateway.currentOffering(),
        throwsA(
          isA<PurchasesException>().having(
            (e) => e.reason,
            'reason',
            PurchaseFailure.network,
          ),
        ),
      );
    });

    test('purchase and restore answer the scripted outcomes', () async {
      final gateway = FakePurchasesGateway()
        ..purchaseOutcome = const PurchasePending()
        ..restoreOutcome = const PurchaseFailed(PurchaseFailure.unknown);
      await gateway.configure(appUserId: _ana);
      final offer = FakePurchasesGateway.sampleOffering.packages.last;

      expect(await gateway.purchase(offer), const PurchasePending());
      expect(
        await gateway.restore(),
        const PurchaseFailed(PurchaseFailure.unknown),
      );
      expect(gateway.calls, [
        'configure:$_ana',
        'purchase:cc_pro_yearly',
        'restore',
      ]);
    });

    test('never works anonymously: purchase before configure is refused', () {
      final gateway = FakePurchasesGateway();
      final offer = FakePurchasesGateway.sampleOffering.packages.first;

      expect(() => gateway.purchase(offer), throwsStateError);
      expect(gateway.restore, throwsStateError);
      expect(gateway.currentOffering, throwsStateError);
    });

    test('logIn switches the store user', () async {
      final gateway = FakePurchasesGateway();
      await gateway.configure(appUserId: _ana);
      await gateway.logIn('other-user');

      expect(gateway.appUserId, 'other-user');
    });
  });

  group('UnavailablePurchasesGateway (no store SDK in this build)', () {
    test('offers nothing and refuses purchases', () async {
      const gateway = UnavailablePurchasesGateway();
      await gateway.configure(appUserId: _ana);

      expect(await gateway.currentOffering(), isNull);
      expect(
        await gateway.purchase(
          FakePurchasesGateway.sampleOffering.packages.first,
        ),
        const PurchaseFailed(PurchaseFailure.storeUnavailable),
      );
      expect(
        await gateway.restore(),
        const PurchaseFailed(PurchaseFailure.storeUnavailable),
      );
    });
  });
}
