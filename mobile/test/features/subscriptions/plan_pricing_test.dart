import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/features/subscriptions/domain/plan_pricing.dart';
import 'package:flutter_test/flutter_test.dart';

PlanOffer _offer(PlanPeriod period, int pesos, {String currency = 'MXN'}) =>
    PlanOffer(
      id: period.name,
      productId: 'cc_pro_${period.name}',
      period: period,
      priceString: '\$$pesos',
      priceMicros: pesos * 1000000,
      currencyCode: currency,
    );

void main() {
  final weekly = _offer(PlanPeriod.weekly, 89);
  final monthly = _offer(PlanPeriod.monthly, 299);
  final yearly = _offer(PlanPeriod.yearly, 2990);

  group('orderedPlans', () {
    test('shortest period first, whatever the store order', () {
      expect(orderedPlans([yearly, weekly, monthly]).map((p) => p.period), [
        PlanPeriod.weekly,
        PlanPeriod.monthly,
        PlanPeriod.yearly,
      ]);
    });
  });

  group('preselectedPlan', () {
    test('the yearly plan when offered', () {
      expect(preselectedPlan([monthly, yearly]), yearly);
    });

    test('else the longest period', () {
      expect(preselectedPlan([weekly, monthly]), monthly);
    });

    test('none for an empty offering', () {
      expect(preselectedPlan(const []), isNull);
    });
  });

  group('savingsPercent (from the store prices, never a literal)', () {
    test('yearly against 12 monthly payments: 16 %, floored', () {
      // 2990 / (12 × 299) = 0.8333… → 16.67 % saved, shown as 16 %.
      expect(savingsPercent(yearly, [monthly, yearly]), 16);
    });

    test('against the most expensive per year of the offering', () {
      // 89 × 52 = 4628 per year; monthly 3588 saves 22.4 %.
      expect(savingsPercent(monthly, [weekly, monthly, yearly]), 22);
      expect(savingsPercent(yearly, [weekly, monthly, yearly]), 35);
      expect(savingsPercent(weekly, [weekly, monthly, yearly]), isNull);
    });

    test('under 10 % is not worth a badge', () {
      final almost = _offer(PlanPeriod.yearly, 3300);
      expect(savingsPercent(almost, [monthly, almost]), isNull);
    });

    test('a lone plan saves nothing', () {
      expect(savingsPercent(yearly, [yearly]), isNull);
    });

    test('prices in another currency are not compared', () {
      final usd = _offer(PlanPeriod.monthly, 20, currency: 'USD');
      expect(savingsPercent(yearly, [usd, yearly]), isNull);
    });
  });

  group('monthlyEquivalentMicros', () {
    test('a yearly price over 12 months, rounded to the micro', () {
      expect(monthlyEquivalentMicros(yearly), 249166667);
    });
  });

  group('formatMoney', () {
    test('es-MX currency with cents', () {
      expect(formatMoney(249166667, 'MXN'), r'$249.17');
    });
  });
}
