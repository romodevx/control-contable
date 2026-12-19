// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

import 'payment_method.dart';
import 'regime_code.dart';

part 'deductibility_advice_request.freezed.dart';
part 'deductibility_advice_request.g.dart';

@Freezed()
abstract class DeductibilityAdviceRequest with _$DeductibilityAdviceRequest {
  const factory DeductibilityAdviceRequest({
    @JsonKey(name: 'regime_code') required RegimeCode regimeCode,

    /// What was bought, as the user typed it. Trimmed and NFC-normalized; no invisible characters (control, format such as zero-width or bidi controls, line or paragraph separators; a zero-width joiner inside an emoji sequence is allowed): `400 validation_failed`, field code `invisible_characters`. Sent to the AI provider only to classify; never stored or logged.
    required String description,

    /// Total paid in centavos, IVA included (subtotal + IVA). Unlike an expense's `amount_cents` (subtotal before IVA), the advisor needs the paid total to apply the dated cash-payment limit (MODULE-expenses §2.5).
    @JsonKey(name: 'amount_cents') required int amountCents,
    @JsonKey(name: 'payment_method') required PaymentMethod paymentMethod,
    @JsonKey(name: 'has_cfdi') required bool hasCfdi,
    @JsonKey(name: 'paid_on') required String paidOn,

    /// A code of `listExpenseCategories` when the user already picked one (`unknown_category` otherwise); `null` lets the advisor classify `description`.
    @JsonKey(includeIfNull: false, name: 'category_code') String? categoryCode,
  }) = _DeductibilityAdviceRequest;

  factory DeductibilityAdviceRequest.fromJson(Map<String, Object?> json) =>
      _$DeductibilityAdviceRequestFromJson(json);
}
