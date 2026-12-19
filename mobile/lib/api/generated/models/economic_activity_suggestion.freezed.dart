// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'economic_activity_suggestion.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$EconomicActivitySuggestion {

 EconomicActivityCode get code;@JsonKey(name: 'sat_description') String get satDescription; String get label; num get confidence;
/// Create a copy of EconomicActivitySuggestion
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$EconomicActivitySuggestionCopyWith<EconomicActivitySuggestion> get copyWith => _$EconomicActivitySuggestionCopyWithImpl<EconomicActivitySuggestion>(this as EconomicActivitySuggestion, _$identity);

  /// Serializes this EconomicActivitySuggestion to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as EconomicActivitySuggestion;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is EconomicActivitySuggestion&&(identical(other.code, _this.code) || other.code == _this.code)&&(identical(other.satDescription, _this.satDescription) || other.satDescription == _this.satDescription)&&(identical(other.label, _this.label) || other.label == _this.label)&&(identical(other.confidence, _this.confidence) || other.confidence == _this.confidence));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as EconomicActivitySuggestion;
  return Object.hash(runtimeType,_this.code,_this.satDescription,_this.label,_this.confidence);
}

@override
String toString() {
  final _this = this as EconomicActivitySuggestion;
  return 'EconomicActivitySuggestion(code: ${_this.code}, satDescription: ${_this.satDescription}, label: ${_this.label}, confidence: ${_this.confidence})';
}


}

/// @nodoc
abstract mixin class $EconomicActivitySuggestionCopyWith<$Res>  {
  factory $EconomicActivitySuggestionCopyWith(EconomicActivitySuggestion value, $Res Function(EconomicActivitySuggestion) _then) = _$EconomicActivitySuggestionCopyWithImpl;
@useResult
$Res call({
 EconomicActivityCode code,@JsonKey(name: 'sat_description') String satDescription, String label, num confidence
});




}
/// @nodoc
class _$EconomicActivitySuggestionCopyWithImpl<$Res>
    implements $EconomicActivitySuggestionCopyWith<$Res> {
  _$EconomicActivitySuggestionCopyWithImpl(this._self, this._then);

  final EconomicActivitySuggestion _self;
  final $Res Function(EconomicActivitySuggestion) _then;

/// Create a copy of EconomicActivitySuggestion
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? code = null,Object? satDescription = null,Object? label = null,Object? confidence = null,}) {
  return _then(EconomicActivitySuggestion(
code: null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as EconomicActivityCode,satDescription: null == satDescription ? _self.satDescription : satDescription // ignore: cast_nullable_to_non_nullable
as String,label: null == label ? _self.label : label // ignore: cast_nullable_to_non_nullable
as String,confidence: null == confidence ? _self.confidence : confidence // ignore: cast_nullable_to_non_nullable
as num,
  ));
}

}


/// Adds pattern-matching-related methods to [EconomicActivitySuggestion].
extension EconomicActivitySuggestionPatterns on EconomicActivitySuggestion {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _EconomicActivitySuggestion value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _EconomicActivitySuggestion() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _EconomicActivitySuggestion value)  $default,){
final _that = this;
switch (_that) {
case _EconomicActivitySuggestion():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _EconomicActivitySuggestion value)?  $default,){
final _that = this;
switch (_that) {
case _EconomicActivitySuggestion() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( EconomicActivityCode code, @JsonKey(name: 'sat_description')  String satDescription,  String label,  num confidence)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _EconomicActivitySuggestion() when $default != null:
return $default(_that.code,_that.satDescription,_that.label,_that.confidence);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( EconomicActivityCode code, @JsonKey(name: 'sat_description')  String satDescription,  String label,  num confidence)  $default,) {final _that = this;
switch (_that) {
case _EconomicActivitySuggestion():
return $default(_that.code,_that.satDescription,_that.label,_that.confidence);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( EconomicActivityCode code, @JsonKey(name: 'sat_description')  String satDescription,  String label,  num confidence)?  $default,) {final _that = this;
switch (_that) {
case _EconomicActivitySuggestion() when $default != null:
return $default(_that.code,_that.satDescription,_that.label,_that.confidence);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _EconomicActivitySuggestion implements EconomicActivitySuggestion {
  const _EconomicActivitySuggestion({required this.code, @JsonKey(name: 'sat_description') required this.satDescription, required this.label, required this.confidence});
  factory _EconomicActivitySuggestion.fromJson(Map<String, dynamic> json) => _$EconomicActivitySuggestionFromJson(json);

@override final  EconomicActivityCode code;
@override@JsonKey(name: 'sat_description') final  String satDescription;
@override final  String label;
@override final  num confidence;

/// Create a copy of EconomicActivitySuggestion
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$EconomicActivitySuggestionCopyWith<_EconomicActivitySuggestion> get copyWith => __$EconomicActivitySuggestionCopyWithImpl<_EconomicActivitySuggestion>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$EconomicActivitySuggestionToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _EconomicActivitySuggestion&&(identical(other.code, code) || other.code == code)&&(identical(other.satDescription, satDescription) || other.satDescription == satDescription)&&(identical(other.label, label) || other.label == label)&&(identical(other.confidence, confidence) || other.confidence == confidence));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,code,satDescription,label,confidence);
}

@override
String toString() {
    return 'EconomicActivitySuggestion(code: $code, satDescription: $satDescription, label: $label, confidence: $confidence)';
}


}

/// @nodoc
abstract mixin class _$EconomicActivitySuggestionCopyWith<$Res> implements $EconomicActivitySuggestionCopyWith<$Res> {
  factory _$EconomicActivitySuggestionCopyWith(_EconomicActivitySuggestion value, $Res Function(_EconomicActivitySuggestion) _then) = __$EconomicActivitySuggestionCopyWithImpl;
@override @useResult
$Res call({
 EconomicActivityCode code,@JsonKey(name: 'sat_description') String satDescription, String label, num confidence
});




}
/// @nodoc
class __$EconomicActivitySuggestionCopyWithImpl<$Res>
    implements _$EconomicActivitySuggestionCopyWith<$Res> {
  __$EconomicActivitySuggestionCopyWithImpl(this._self, this._then);

  final _EconomicActivitySuggestion _self;
  final $Res Function(_EconomicActivitySuggestion) _then;

/// Create a copy of EconomicActivitySuggestion
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? code = null,Object? satDescription = null,Object? label = null,Object? confidence = null,}) {
  return _then(_EconomicActivitySuggestion(
code: null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as EconomicActivityCode,satDescription: null == satDescription ? _self.satDescription : satDescription // ignore: cast_nullable_to_non_nullable
as String,label: null == label ? _self.label : label // ignore: cast_nullable_to_non_nullable
as String,confidence: null == confidence ? _self.confidence : confidence // ignore: cast_nullable_to_non_nullable
as num,
  ));
}


}

// dart format on
