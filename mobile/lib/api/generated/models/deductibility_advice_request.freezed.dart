// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'deductibility_advice_request.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$DeductibilityAdviceRequest {

@JsonKey(name: 'regime_code') RegimeCode get regimeCode;/// What was bought, as the user typed it. Trimmed and NFC-normalized; no invisible characters (control, format such as zero-width or bidi controls, line or paragraph separators; a zero-width joiner inside an emoji sequence is allowed): `400 validation_failed`, field code `invisible_characters`. Sent to the AI provider only to classify; never stored or logged.
 String get description;/// Total paid in centavos, IVA included (subtotal + IVA). Unlike an expense's `amount_cents` (subtotal before IVA), the advisor needs the paid total to apply the dated cash-payment limit (MODULE-expenses §2.5).
@JsonKey(name: 'amount_cents') int get amountCents;@JsonKey(name: 'payment_method') PaymentMethod get paymentMethod;@JsonKey(name: 'has_cfdi') bool get hasCfdi;@JsonKey(name: 'paid_on') String get paidOn;/// A code of `listExpenseCategories` when the user already picked one (`unknown_category` otherwise); `null` lets the advisor classify `description`.
@JsonKey(includeIfNull: false, name: 'category_code') String? get categoryCode;
/// Create a copy of DeductibilityAdviceRequest
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DeductibilityAdviceRequestCopyWith<DeductibilityAdviceRequest> get copyWith => _$DeductibilityAdviceRequestCopyWithImpl<DeductibilityAdviceRequest>(this as DeductibilityAdviceRequest, _$identity);

  /// Serializes this DeductibilityAdviceRequest to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as DeductibilityAdviceRequest;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DeductibilityAdviceRequest&&(identical(other.regimeCode, _this.regimeCode) || other.regimeCode == _this.regimeCode)&&(identical(other.description, _this.description) || other.description == _this.description)&&(identical(other.amountCents, _this.amountCents) || other.amountCents == _this.amountCents)&&(identical(other.paymentMethod, _this.paymentMethod) || other.paymentMethod == _this.paymentMethod)&&(identical(other.hasCfdi, _this.hasCfdi) || other.hasCfdi == _this.hasCfdi)&&(identical(other.paidOn, _this.paidOn) || other.paidOn == _this.paidOn)&&(identical(other.categoryCode, _this.categoryCode) || other.categoryCode == _this.categoryCode));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as DeductibilityAdviceRequest;
  return Object.hash(runtimeType,_this.regimeCode,_this.description,_this.amountCents,_this.paymentMethod,_this.hasCfdi,_this.paidOn,_this.categoryCode);
}

@override
String toString() {
  final _this = this as DeductibilityAdviceRequest;
  return 'DeductibilityAdviceRequest(regimeCode: ${_this.regimeCode}, description: ${_this.description}, amountCents: ${_this.amountCents}, paymentMethod: ${_this.paymentMethod}, hasCfdi: ${_this.hasCfdi}, paidOn: ${_this.paidOn}, categoryCode: ${_this.categoryCode})';
}


}

/// @nodoc
abstract mixin class $DeductibilityAdviceRequestCopyWith<$Res>  {
  factory $DeductibilityAdviceRequestCopyWith(DeductibilityAdviceRequest value, $Res Function(DeductibilityAdviceRequest) _then) = _$DeductibilityAdviceRequestCopyWithImpl;
@useResult
$Res call({
@JsonKey(name: 'regime_code') RegimeCode regimeCode, String description,@JsonKey(name: 'amount_cents') int amountCents,@JsonKey(name: 'payment_method') PaymentMethod paymentMethod,@JsonKey(name: 'has_cfdi') bool hasCfdi,@JsonKey(name: 'paid_on') String paidOn,@JsonKey(includeIfNull: false, name: 'category_code') String? categoryCode
});




}
/// @nodoc
class _$DeductibilityAdviceRequestCopyWithImpl<$Res>
    implements $DeductibilityAdviceRequestCopyWith<$Res> {
  _$DeductibilityAdviceRequestCopyWithImpl(this._self, this._then);

  final DeductibilityAdviceRequest _self;
  final $Res Function(DeductibilityAdviceRequest) _then;

/// Create a copy of DeductibilityAdviceRequest
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? regimeCode = null,Object? description = null,Object? amountCents = null,Object? paymentMethod = null,Object? hasCfdi = null,Object? paidOn = null,Object? categoryCode = freezed,}) {
  return _then(DeductibilityAdviceRequest(
regimeCode: null == regimeCode ? _self.regimeCode : regimeCode // ignore: cast_nullable_to_non_nullable
as RegimeCode,description: null == description ? _self.description : description // ignore: cast_nullable_to_non_nullable
as String,amountCents: null == amountCents ? _self.amountCents : amountCents // ignore: cast_nullable_to_non_nullable
as int,paymentMethod: null == paymentMethod ? _self.paymentMethod : paymentMethod // ignore: cast_nullable_to_non_nullable
as PaymentMethod,hasCfdi: null == hasCfdi ? _self.hasCfdi : hasCfdi // ignore: cast_nullable_to_non_nullable
as bool,paidOn: null == paidOn ? _self.paidOn : paidOn // ignore: cast_nullable_to_non_nullable
as String,categoryCode: freezed == categoryCode ? _self.categoryCode : categoryCode // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [DeductibilityAdviceRequest].
extension DeductibilityAdviceRequestPatterns on DeductibilityAdviceRequest {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _DeductibilityAdviceRequest value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _DeductibilityAdviceRequest() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _DeductibilityAdviceRequest value)  $default,){
final _that = this;
switch (_that) {
case _DeductibilityAdviceRequest():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _DeductibilityAdviceRequest value)?  $default,){
final _that = this;
switch (_that) {
case _DeductibilityAdviceRequest() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function(@JsonKey(name: 'regime_code')  RegimeCode regimeCode,  String description, @JsonKey(name: 'amount_cents')  int amountCents, @JsonKey(name: 'payment_method')  PaymentMethod paymentMethod, @JsonKey(name: 'has_cfdi')  bool hasCfdi, @JsonKey(name: 'paid_on')  String paidOn, @JsonKey(includeIfNull: false, name: 'category_code')  String? categoryCode)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _DeductibilityAdviceRequest() when $default != null:
return $default(_that.regimeCode,_that.description,_that.amountCents,_that.paymentMethod,_that.hasCfdi,_that.paidOn,_that.categoryCode);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function(@JsonKey(name: 'regime_code')  RegimeCode regimeCode,  String description, @JsonKey(name: 'amount_cents')  int amountCents, @JsonKey(name: 'payment_method')  PaymentMethod paymentMethod, @JsonKey(name: 'has_cfdi')  bool hasCfdi, @JsonKey(name: 'paid_on')  String paidOn, @JsonKey(includeIfNull: false, name: 'category_code')  String? categoryCode)  $default,) {final _that = this;
switch (_that) {
case _DeductibilityAdviceRequest():
return $default(_that.regimeCode,_that.description,_that.amountCents,_that.paymentMethod,_that.hasCfdi,_that.paidOn,_that.categoryCode);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function(@JsonKey(name: 'regime_code')  RegimeCode regimeCode,  String description, @JsonKey(name: 'amount_cents')  int amountCents, @JsonKey(name: 'payment_method')  PaymentMethod paymentMethod, @JsonKey(name: 'has_cfdi')  bool hasCfdi, @JsonKey(name: 'paid_on')  String paidOn, @JsonKey(includeIfNull: false, name: 'category_code')  String? categoryCode)?  $default,) {final _that = this;
switch (_that) {
case _DeductibilityAdviceRequest() when $default != null:
return $default(_that.regimeCode,_that.description,_that.amountCents,_that.paymentMethod,_that.hasCfdi,_that.paidOn,_that.categoryCode);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _DeductibilityAdviceRequest implements DeductibilityAdviceRequest {
  const _DeductibilityAdviceRequest({@JsonKey(name: 'regime_code') required this.regimeCode, required this.description, @JsonKey(name: 'amount_cents') required this.amountCents, @JsonKey(name: 'payment_method') required this.paymentMethod, @JsonKey(name: 'has_cfdi') required this.hasCfdi, @JsonKey(name: 'paid_on') required this.paidOn, @JsonKey(includeIfNull: false, name: 'category_code') this.categoryCode});
  factory _DeductibilityAdviceRequest.fromJson(Map<String, dynamic> json) => _$DeductibilityAdviceRequestFromJson(json);

@override@JsonKey(name: 'regime_code') final  RegimeCode regimeCode;
/// What was bought, as the user typed it. Trimmed and NFC-normalized; no invisible characters (control, format such as zero-width or bidi controls, line or paragraph separators; a zero-width joiner inside an emoji sequence is allowed): `400 validation_failed`, field code `invisible_characters`. Sent to the AI provider only to classify; never stored or logged.
@override final  String description;
/// Total paid in centavos, IVA included (subtotal + IVA). Unlike an expense's `amount_cents` (subtotal before IVA), the advisor needs the paid total to apply the dated cash-payment limit (MODULE-expenses §2.5).
@override@JsonKey(name: 'amount_cents') final  int amountCents;
@override@JsonKey(name: 'payment_method') final  PaymentMethod paymentMethod;
@override@JsonKey(name: 'has_cfdi') final  bool hasCfdi;
@override@JsonKey(name: 'paid_on') final  String paidOn;
/// A code of `listExpenseCategories` when the user already picked one (`unknown_category` otherwise); `null` lets the advisor classify `description`.
@override@JsonKey(includeIfNull: false, name: 'category_code') final  String? categoryCode;

/// Create a copy of DeductibilityAdviceRequest
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$DeductibilityAdviceRequestCopyWith<_DeductibilityAdviceRequest> get copyWith => __$DeductibilityAdviceRequestCopyWithImpl<_DeductibilityAdviceRequest>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$DeductibilityAdviceRequestToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _DeductibilityAdviceRequest&&(identical(other.regimeCode, regimeCode) || other.regimeCode == regimeCode)&&(identical(other.description, description) || other.description == description)&&(identical(other.amountCents, amountCents) || other.amountCents == amountCents)&&(identical(other.paymentMethod, paymentMethod) || other.paymentMethod == paymentMethod)&&(identical(other.hasCfdi, hasCfdi) || other.hasCfdi == hasCfdi)&&(identical(other.paidOn, paidOn) || other.paidOn == paidOn)&&(identical(other.categoryCode, categoryCode) || other.categoryCode == categoryCode));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,regimeCode,description,amountCents,paymentMethod,hasCfdi,paidOn,categoryCode);
}

@override
String toString() {
    return 'DeductibilityAdviceRequest(regimeCode: $regimeCode, description: $description, amountCents: $amountCents, paymentMethod: $paymentMethod, hasCfdi: $hasCfdi, paidOn: $paidOn, categoryCode: $categoryCode)';
}


}

/// @nodoc
abstract mixin class _$DeductibilityAdviceRequestCopyWith<$Res> implements $DeductibilityAdviceRequestCopyWith<$Res> {
  factory _$DeductibilityAdviceRequestCopyWith(_DeductibilityAdviceRequest value, $Res Function(_DeductibilityAdviceRequest) _then) = __$DeductibilityAdviceRequestCopyWithImpl;
@override @useResult
$Res call({
@JsonKey(name: 'regime_code') RegimeCode regimeCode, String description,@JsonKey(name: 'amount_cents') int amountCents,@JsonKey(name: 'payment_method') PaymentMethod paymentMethod,@JsonKey(name: 'has_cfdi') bool hasCfdi,@JsonKey(name: 'paid_on') String paidOn,@JsonKey(includeIfNull: false, name: 'category_code') String? categoryCode
});




}
/// @nodoc
class __$DeductibilityAdviceRequestCopyWithImpl<$Res>
    implements _$DeductibilityAdviceRequestCopyWith<$Res> {
  __$DeductibilityAdviceRequestCopyWithImpl(this._self, this._then);

  final _DeductibilityAdviceRequest _self;
  final $Res Function(_DeductibilityAdviceRequest) _then;

/// Create a copy of DeductibilityAdviceRequest
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? regimeCode = null,Object? description = null,Object? amountCents = null,Object? paymentMethod = null,Object? hasCfdi = null,Object? paidOn = null,Object? categoryCode = freezed,}) {
  return _then(_DeductibilityAdviceRequest(
regimeCode: null == regimeCode ? _self.regimeCode : regimeCode // ignore: cast_nullable_to_non_nullable
as RegimeCode,description: null == description ? _self.description : description // ignore: cast_nullable_to_non_nullable
as String,amountCents: null == amountCents ? _self.amountCents : amountCents // ignore: cast_nullable_to_non_nullable
as int,paymentMethod: null == paymentMethod ? _self.paymentMethod : paymentMethod // ignore: cast_nullable_to_non_nullable
as PaymentMethod,hasCfdi: null == hasCfdi ? _self.hasCfdi : hasCfdi // ignore: cast_nullable_to_non_nullable
as bool,paidOn: null == paidOn ? _self.paidOn : paidOn // ignore: cast_nullable_to_non_nullable
as String,categoryCode: freezed == categoryCode ? _self.categoryCode : categoryCode // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
