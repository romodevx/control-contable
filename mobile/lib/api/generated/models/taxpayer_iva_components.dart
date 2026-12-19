// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

import 'non_negative_cents.dart';

part 'taxpayer_iva_components.freezed.dart';
part 'taxpayer_iva_components.g.dart';

/// Server-computed monthly IVA components consolidated across all of this taxpayer's regimes from the same inputs used for `totals.iva`; the client must not sum regimes. They reconcile to `totals.iva.amount_cents` as charged_collected_cents minus definitive_excluded_cents minus creditable_paid_cents minus withheld_from_taxpayer_cents. A positive result is payable and a negative result is a saldo a favor. All values are integer centavos (LIVA 1, 1-B and 5-D).
@Freezed()
abstract class TaxpayerIvaComponents with _$TaxpayerIvaComponents {
  const factory TaxpayerIvaComponents({
    @JsonKey(name: 'charged_collected_cents')
    required NonNegativeCents chargedCollectedCents,
    @JsonKey(name: 'creditable_paid_cents')
    required NonNegativeCents creditablePaidCents,
    @JsonKey(name: 'withheld_from_taxpayer_cents')
    required NonNegativeCents withheldFromTaxpayerCents,

    /// IVA already definitive via withholding (625 under LIVA 18-M ⚠️); 0 otherwise.
    @JsonKey(name: 'definitive_excluded_cents')
    required NonNegativeCents definitiveExcludedCents,
  }) = _TaxpayerIvaComponents;

  factory TaxpayerIvaComponents.fromJson(Map<String, Object?> json) =>
      _$TaxpayerIvaComponentsFromJson(json);
}
