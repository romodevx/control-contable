import 'package:flutter/foundation.dart';

/// How often a store plan renews.
enum PlanPeriod {
  /// Every week.
  weekly(perYear: 52),

  /// Every month.
  monthly(perYear: 12),

  /// Every year.
  yearly(perYear: 1);

  new({required this.perYear});

  /// Renewals in one year: how a price of this period is annualized.
  final int perYear;
}

/// The store the app buys through: it decides the store-required legal copy
/// and where a subscription is managed.
enum StorePlatform {
  /// Apple's App Store (iOS).
  appStore('app_store'),

  /// Google Play (Android).
  playStore('play_store');

  new(this.wireName);

  /// The store's name in RevenueCat and in the contract (`SubscriptionStore`).
  final String wireName;
}

/// One package of the store's current offering: what the Planes screen
/// lists. Prices come from the store, never from code (ADR-0019 D11).
@immutable
class PlanOffer {
  /// A package [id] selling [productId] every [period] at [priceString].
  const new({
    required this.id,
    required this.productId,
    required this.period,
    required this.priceString,
    required this.priceMicros,
    required this.currencyCode,
  });

  /// The package identifier in the offering (`$rc_annual`).
  final String id;

  /// The store product (`kt_pro_yearly`).
  final String productId;

  /// How often it renews.
  final PlanPeriod period;

  /// The store's localized price, shown as is (`$2,990.00`).
  final String priceString;

  /// The price in millionths of [currencyCode], for comparisons only.
  final int priceMicros;

  /// ISO 4217 code of the price (`MXN`).
  final String currencyCode;

  /// What one year of this plan costs, in millionths: O(1).
  int get annualMicros => priceMicros * period.perYear;
}

/// The store's current offering: 2 or 3 packages in practice.
@immutable
class PlanOffering {
  /// The offering of [packages].
  const new(this.packages);

  /// The packages, in the store's order.
  final List<PlanOffer> packages;
}

/// Why a store operation did not complete.
enum PurchaseFailure {
  /// The store could not be reached (offline).
  network,

  /// Purchases are not allowed on this device (parental controls, MDM).
  notAllowed,

  /// This build has no store to buy through.
  storeUnavailable,

  /// Anything else the store reported.
  unknown,
}

/// What a store purchase or restore ended in.
@immutable
sealed class PurchaseOutcome {
  const new();
}

/// The store charged (or restored) the purchase. Access still comes only
/// from the server after a sync (threat model T12).
final class PurchaseSucceeded extends PurchaseOutcome {
  /// The outcome.
  const new();
}

/// The person closed the store sheet: nothing was charged.
final class PurchaseCancelled extends PurchaseOutcome {
  /// The outcome.
  const new();
}

/// The store accepted the purchase but has not charged yet (Ask to Buy, a
/// slow card); it may complete later.
final class PurchasePending extends PurchaseOutcome {
  /// The outcome.
  const new();
}

/// The store refused or failed the operation for [reason].
final class PurchaseFailed extends PurchaseOutcome {
  /// The failure for [reason].
  const new(this.reason);

  /// Why it failed.
  final PurchaseFailure reason;

  @override
  bool operator ==(Object other) =>
      other is PurchaseFailed && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;
}

/// Thrown by a store read (the offering) that failed for [reason].
@immutable
class PurchasesException implements Exception {
  /// The failure for [reason].
  const new(this.reason);

  /// Why it failed.
  final PurchaseFailure reason;

  @override
  String toString() => 'PurchasesException(${reason.name})';
}
