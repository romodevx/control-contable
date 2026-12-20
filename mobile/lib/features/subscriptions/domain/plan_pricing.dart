import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:intl/intl.dart';

/// The smallest saving the Planes screen advertises (PLAN-subscriptions §7).
const int minAdvertisedSavingsPercent = 10;

/// Months in a year, for the yearly plan's monthly equivalent.
const int _monthsPerYear = 12;

/// Millionths in one currency unit.
const int _microsPerUnit = 1000000;

/// [plans] with the shortest period first: O(p log p) for p packages.
List<PlanOffer> orderedPlans(Iterable<PlanOffer> plans) =>
    [...plans]..sort((a, b) => b.period.perYear.compareTo(a.period.perYear));

/// The plan selected when the Planes screen opens: the yearly one when
/// offered, else the longest period; `null` for no plans. O(p).
PlanOffer? preselectedPlan(Iterable<PlanOffer> plans) => plans.fold<PlanOffer?>(
  null,
  (best, plan) =>
      best == null || plan.period.perYear < best.period.perYear ? plan : best,
);

/// How much [plan] saves per year against the most expensive per year of
/// [plans] in the same currency, as a whole percent rounded down (never
/// overstated); `null` below [minAdvertisedSavingsPercent] or when there
/// is nothing to compare. Computed from the store prices only. O(p).
int? savingsPercent(PlanOffer plan, Iterable<PlanOffer> plans) {
  final baseline = plans
      .where((other) => other.currencyCode == plan.currencyCode)
      .map((other) => other.annualMicros)
      .fold(0, (max, annual) => annual > max ? annual : max);
  if (baseline <= plan.annualMicros) return null;
  final percent = (baseline - plan.annualMicros) * 100 ~/ baseline;
  return percent >= minAdvertisedSavingsPercent ? percent : null;
}

/// What [plan] costs per month, in millionths, rounded to the nearest one.
int monthlyEquivalentMicros(PlanOffer plan) =>
    (plan.annualMicros / _monthsPerYear).round();

/// [micros] of [currencyCode] as es-MX money with cents (`$249.17`).
String formatMoney(int micros, String currencyCode) =>
    NumberFormat.simpleCurrency(
      locale: 'es_MX',
      name: currencyCode,
    ).format(micros / _microsPerUnit);
