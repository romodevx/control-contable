// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'taxpayer_economic_activity.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$TaxpayerEconomicActivity {

 EconomicActivityCode get code;@JsonKey(name: 'sat_description') String get satDescription; String get label; TaxpayerEconomicActivitySource get source;@JsonKey(name: 'confirmed_at') DateTime get confirmedAt;
/// Create a copy of TaxpayerEconomicActivity
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TaxpayerEconomicActivityCopyWith<TaxpayerEconomicActivity> get copyWith => _$TaxpayerEconomicActivityCopyWithImpl<TaxpayerEconomicActivity>(this as TaxpayerEconomicActivity, _$identity);

  /// Serializes this TaxpayerEconomicActivity to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as TaxpayerEconomicActivity;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TaxpayerEconomicActivity&&(identical(other.code, _this.code) || other.code == _this.code)&&(identical(other.satDescription, _this.satDescription) || other.satDescription == _this.satDescription)&&(identical(other.label, _this.label) || other.label == _this.label)&&(identical(other.source, _this.source) || other.source == _this.source)&&(identical(other.confirmedAt, _this.confirmedAt) || other.confirmedAt == _this.confirmedAt));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as TaxpayerEconomicActivity;
  return Object.hash(runtimeType,_this.code,_this.satDescription,_this.label,_this.source,_this.confirmedAt);
}

@override
String toString() {
  final _this = this as TaxpayerEconomicActivity;
  return 'TaxpayerEconomicActivity(code: ${_this.code}, satDescription: ${_this.satDescription}, label: ${_this.label}, source: ${_this.source}, confirmedAt: ${_this.confirmedAt})';
}


}

/// @nodoc
abstract mixin class $TaxpayerEconomicActivityCopyWith<$Res>  {
  factory $TaxpayerEconomicActivityCopyWith(TaxpayerEconomicActivity value, $Res Function(TaxpayerEconomicActivity) _then) = _$TaxpayerEconomicActivityCopyWithImpl;
@useResult
$Res call({
 EconomicActivityCode code,@JsonKey(name: 'sat_description') String satDescription, String label, TaxpayerEconomicActivitySource source,@JsonKey(name: 'confirmed_at') DateTime confirmedAt
});




}
/// @nodoc
class _$TaxpayerEconomicActivityCopyWithImpl<$Res>
    implements $TaxpayerEconomicActivityCopyWith<$Res> {
  _$TaxpayerEconomicActivityCopyWithImpl(this._self, this._then);

  final TaxpayerEconomicActivity _self;
  final $Res Function(TaxpayerEconomicActivity) _then;

/// Create a copy of TaxpayerEconomicActivity
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? code = null,Object? satDescription = null,Object? label = null,Object? source = null,Object? confirmedAt = null,}) {
  return _then(TaxpayerEconomicActivity(
code: null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as EconomicActivityCode,satDescription: null == satDescription ? _self.satDescription : satDescription // ignore: cast_nullable_to_non_nullable
as String,label: null == label ? _self.label : label // ignore: cast_nullable_to_non_nullable
as String,source: null == source ? _self.source : source // ignore: cast_nullable_to_non_nullable
as TaxpayerEconomicActivitySource,confirmedAt: null == confirmedAt ? _self.confirmedAt : confirmedAt // ignore: cast_nullable_to_non_nullable
as DateTime,
  ));
}

}


/// Adds pattern-matching-related methods to [TaxpayerEconomicActivity].
extension TaxpayerEconomicActivityPatterns on TaxpayerEconomicActivity {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _TaxpayerEconomicActivity value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _TaxpayerEconomicActivity() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _TaxpayerEconomicActivity value)  $default,){
final _that = this;
switch (_that) {
case _TaxpayerEconomicActivity():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _TaxpayerEconomicActivity value)?  $default,){
final _that = this;
switch (_that) {
case _TaxpayerEconomicActivity() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( EconomicActivityCode code, @JsonKey(name: 'sat_description')  String satDescription,  String label,  TaxpayerEconomicActivitySource source, @JsonKey(name: 'confirmed_at')  DateTime confirmedAt)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _TaxpayerEconomicActivity() when $default != null:
return $default(_that.code,_that.satDescription,_that.label,_that.source,_that.confirmedAt);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( EconomicActivityCode code, @JsonKey(name: 'sat_description')  String satDescription,  String label,  TaxpayerEconomicActivitySource source, @JsonKey(name: 'confirmed_at')  DateTime confirmedAt)  $default,) {final _that = this;
switch (_that) {
case _TaxpayerEconomicActivity():
return $default(_that.code,_that.satDescription,_that.label,_that.source,_that.confirmedAt);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( EconomicActivityCode code, @JsonKey(name: 'sat_description')  String satDescription,  String label,  TaxpayerEconomicActivitySource source, @JsonKey(name: 'confirmed_at')  DateTime confirmedAt)?  $default,) {final _that = this;
switch (_that) {
case _TaxpayerEconomicActivity() when $default != null:
return $default(_that.code,_that.satDescription,_that.label,_that.source,_that.confirmedAt);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _TaxpayerEconomicActivity implements TaxpayerEconomicActivity {
  const _TaxpayerEconomicActivity({required this.code, @JsonKey(name: 'sat_description') required this.satDescription, required this.label, required this.source, @JsonKey(name: 'confirmed_at') required this.confirmedAt});
  factory _TaxpayerEconomicActivity.fromJson(Map<String, dynamic> json) => _$TaxpayerEconomicActivityFromJson(json);

@override final  EconomicActivityCode code;
@override@JsonKey(name: 'sat_description') final  String satDescription;
@override final  String label;
@override final  TaxpayerEconomicActivitySource source;
@override@JsonKey(name: 'confirmed_at') final  DateTime confirmedAt;

/// Create a copy of TaxpayerEconomicActivity
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$TaxpayerEconomicActivityCopyWith<_TaxpayerEconomicActivity> get copyWith => __$TaxpayerEconomicActivityCopyWithImpl<_TaxpayerEconomicActivity>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$TaxpayerEconomicActivityToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _TaxpayerEconomicActivity&&(identical(other.code, code) || other.code == code)&&(identical(other.satDescription, satDescription) || other.satDescription == satDescription)&&(identical(other.label, label) || other.label == label)&&(identical(other.source, source) || other.source == source)&&(identical(other.confirmedAt, confirmedAt) || other.confirmedAt == confirmedAt));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,code,satDescription,label,source,confirmedAt);
}

@override
String toString() {
    return 'TaxpayerEconomicActivity(code: $code, satDescription: $satDescription, label: $label, source: $source, confirmedAt: $confirmedAt)';
}


}

/// @nodoc
abstract mixin class _$TaxpayerEconomicActivityCopyWith<$Res> implements $TaxpayerEconomicActivityCopyWith<$Res> {
  factory _$TaxpayerEconomicActivityCopyWith(_TaxpayerEconomicActivity value, $Res Function(_TaxpayerEconomicActivity) _then) = __$TaxpayerEconomicActivityCopyWithImpl;
@override @useResult
$Res call({
 EconomicActivityCode code,@JsonKey(name: 'sat_description') String satDescription, String label, TaxpayerEconomicActivitySource source,@JsonKey(name: 'confirmed_at') DateTime confirmedAt
});




}
/// @nodoc
class __$TaxpayerEconomicActivityCopyWithImpl<$Res>
    implements _$TaxpayerEconomicActivityCopyWith<$Res> {
  __$TaxpayerEconomicActivityCopyWithImpl(this._self, this._then);

  final _TaxpayerEconomicActivity _self;
  final $Res Function(_TaxpayerEconomicActivity) _then;

/// Create a copy of TaxpayerEconomicActivity
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? code = null,Object? satDescription = null,Object? label = null,Object? source = null,Object? confirmedAt = null,}) {
  return _then(_TaxpayerEconomicActivity(
code: null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as EconomicActivityCode,satDescription: null == satDescription ? _self.satDescription : satDescription // ignore: cast_nullable_to_non_nullable
as String,label: null == label ? _self.label : label // ignore: cast_nullable_to_non_nullable
as String,source: null == source ? _self.source : source // ignore: cast_nullable_to_non_nullable
as TaxpayerEconomicActivitySource,confirmedAt: null == confirmedAt ? _self.confirmedAt : confirmedAt // ignore: cast_nullable_to_non_nullable
as DateTime,
  ));
}


}

// dart format on
