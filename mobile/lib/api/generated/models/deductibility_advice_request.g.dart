// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'deductibility_advice_request.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_DeductibilityAdviceRequest _$DeductibilityAdviceRequestFromJson(
  Map<String, dynamic> json,
) => _DeductibilityAdviceRequest(
  regimeCode: json['regime_code'] as RegimeCode,
  description: json['description'] as String,
  amountCents: (json['amount_cents'] as num).toInt(),
  paymentMethod: PaymentMethod.fromJson(json['payment_method'] as String),
  hasCfdi: json['has_cfdi'] as bool,
  paidOn: json['paid_on'] as String,
  categoryCode: json['category_code'] as String?,
);

Map<String, dynamic> _$DeductibilityAdviceRequestToJson(
  _DeductibilityAdviceRequest instance,
) => <String, dynamic>{
  'regime_code': instance.regimeCode,
  'description': instance.description,
  'amount_cents': instance.amountCents,
  'payment_method': _$PaymentMethodEnumMap[instance.paymentMethod]!,
  'has_cfdi': instance.hasCfdi,
  'paid_on': instance.paidOn,
  'category_code': ?instance.categoryCode,
};

const _$PaymentMethodEnumMap = {
  PaymentMethod.cash: 'cash',
  PaymentMethod.transfer: 'transfer',
  PaymentMethod.cardDebit: 'card_debit',
  PaymentMethod.cardCredit: 'card_credit',
  PaymentMethod.check: 'check',
  PaymentMethod.eWallet: 'e_wallet',
  PaymentMethod.other: 'other',
  PaymentMethod.$unknown: r'$unknown',
};
