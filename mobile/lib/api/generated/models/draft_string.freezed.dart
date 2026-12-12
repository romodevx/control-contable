// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'draft_string.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$DraftString {

@JsonKey(includeIfNull: true) String? get value; num get confidence;
/// Create a copy of DraftString
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DraftStringCopyWith<DraftString> get copyWith => _$DraftStringCopyWithImpl<DraftString>(this as DraftString, _$identity);

  /// Serializes this DraftString to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as DraftString;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DraftString&&(identical(other.value, _this.value) || other.value == _this.value)&&(identical(other.confidence, _this.confidence) || other.confidence == _this.confidence));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as DraftString;
  return Object.hash(runtimeType,_this.value,_this.confidence);
}

@override
String toString() {
  final _this = this as DraftString;
  return 'DraftString(value: ${_this.value}, confidence: ${_this.confidence})';
}


}

/// @nodoc
abstract mixin class $DraftStringCopyWith<$Res>  {
  factory $DraftStringCopyWith(DraftString value, $Res Function(DraftString) _then) = _$DraftStringCopyWithImpl;
@useResult
$Res call({
@JsonKey(includeIfNull: true) String? value, num confidence
});




}
/// @nodoc
class _$DraftStringCopyWithImpl<$Res>
    implements $DraftStringCopyWith<$Res> {
  _$DraftStringCopyWithImpl(this._self, this._then);

  final DraftString _self;
  final $Res Function(DraftString) _then;

/// Create a copy of DraftString
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? value = freezed,Object? confidence = null,}) {
  return _then(DraftString(
value: freezed == value ? _self.value : value // ignore: cast_nullable_to_non_nullable
as String?,confidence: null == confidence ? _self.confidence : confidence // ignore: cast_nullable_to_non_nullable
as num,
  ));
}

}


/// Adds pattern-matching-related methods to [DraftString].
extension DraftStringPatterns on DraftString {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _DraftString value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _DraftString() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _DraftString value)  $default,){
final _that = this;
switch (_that) {
case _DraftString():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _DraftString value)?  $default,){
final _that = this;
switch (_that) {
case _DraftString() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function(@JsonKey(includeIfNull: true)  String? value,  num confidence)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _DraftString() when $default != null:
return $default(_that.value,_that.confidence);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function(@JsonKey(includeIfNull: true)  String? value,  num confidence)  $default,) {final _that = this;
switch (_that) {
case _DraftString():
return $default(_that.value,_that.confidence);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function(@JsonKey(includeIfNull: true)  String? value,  num confidence)?  $default,) {final _that = this;
switch (_that) {
case _DraftString() when $default != null:
return $default(_that.value,_that.confidence);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _DraftString implements DraftString {
  const _DraftString({@JsonKey(includeIfNull: true) required this.value, required this.confidence});
  factory _DraftString.fromJson(Map<String, dynamic> json) => _$DraftStringFromJson(json);

@override@JsonKey(includeIfNull: true) final  String? value;
@override final  num confidence;

/// Create a copy of DraftString
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$DraftStringCopyWith<_DraftString> get copyWith => __$DraftStringCopyWithImpl<_DraftString>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$DraftStringToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _DraftString&&(identical(other.value, value) || other.value == value)&&(identical(other.confidence, confidence) || other.confidence == confidence));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,value,confidence);
}

@override
String toString() {
    return 'DraftString(value: $value, confidence: $confidence)';
}


}

/// @nodoc
abstract mixin class _$DraftStringCopyWith<$Res> implements $DraftStringCopyWith<$Res> {
  factory _$DraftStringCopyWith(_DraftString value, $Res Function(_DraftString) _then) = __$DraftStringCopyWithImpl;
@override @useResult
$Res call({
@JsonKey(includeIfNull: true) String? value, num confidence
});




}
/// @nodoc
class __$DraftStringCopyWithImpl<$Res>
    implements _$DraftStringCopyWith<$Res> {
  __$DraftStringCopyWithImpl(this._self, this._then);

  final _DraftString _self;
  final $Res Function(_DraftString) _then;

/// Create a copy of DraftString
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? value = freezed,Object? confidence = null,}) {
  return _then(_DraftString(
value: freezed == value ? _self.value : value // ignore: cast_nullable_to_non_nullable
as String?,confidence: null == confidence ? _self.confidence : confidence // ignore: cast_nullable_to_non_nullable
as num,
  ));
}


}

// dart format on
