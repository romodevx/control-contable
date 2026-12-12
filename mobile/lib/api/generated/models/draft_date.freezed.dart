// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'draft_date.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$DraftDate {

@JsonKey(includeIfNull: true) String? get value; num get confidence;
/// Create a copy of DraftDate
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DraftDateCopyWith<DraftDate> get copyWith => _$DraftDateCopyWithImpl<DraftDate>(this as DraftDate, _$identity);

  /// Serializes this DraftDate to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as DraftDate;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DraftDate&&(identical(other.value, _this.value) || other.value == _this.value)&&(identical(other.confidence, _this.confidence) || other.confidence == _this.confidence));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as DraftDate;
  return Object.hash(runtimeType,_this.value,_this.confidence);
}

@override
String toString() {
  final _this = this as DraftDate;
  return 'DraftDate(value: ${_this.value}, confidence: ${_this.confidence})';
}


}

/// @nodoc
abstract mixin class $DraftDateCopyWith<$Res>  {
  factory $DraftDateCopyWith(DraftDate value, $Res Function(DraftDate) _then) = _$DraftDateCopyWithImpl;
@useResult
$Res call({
@JsonKey(includeIfNull: true) String? value, num confidence
});




}
/// @nodoc
class _$DraftDateCopyWithImpl<$Res>
    implements $DraftDateCopyWith<$Res> {
  _$DraftDateCopyWithImpl(this._self, this._then);

  final DraftDate _self;
  final $Res Function(DraftDate) _then;

/// Create a copy of DraftDate
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? value = freezed,Object? confidence = null,}) {
  return _then(DraftDate(
value: freezed == value ? _self.value : value // ignore: cast_nullable_to_non_nullable
as String?,confidence: null == confidence ? _self.confidence : confidence // ignore: cast_nullable_to_non_nullable
as num,
  ));
}

}


/// Adds pattern-matching-related methods to [DraftDate].
extension DraftDatePatterns on DraftDate {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _DraftDate value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _DraftDate() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _DraftDate value)  $default,){
final _that = this;
switch (_that) {
case _DraftDate():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _DraftDate value)?  $default,){
final _that = this;
switch (_that) {
case _DraftDate() when $default != null:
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
case _DraftDate() when $default != null:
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
case _DraftDate():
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
case _DraftDate() when $default != null:
return $default(_that.value,_that.confidence);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _DraftDate implements DraftDate {
  const _DraftDate({@JsonKey(includeIfNull: true) required this.value, required this.confidence});
  factory _DraftDate.fromJson(Map<String, dynamic> json) => _$DraftDateFromJson(json);

@override@JsonKey(includeIfNull: true) final  String? value;
@override final  num confidence;

/// Create a copy of DraftDate
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$DraftDateCopyWith<_DraftDate> get copyWith => __$DraftDateCopyWithImpl<_DraftDate>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$DraftDateToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _DraftDate&&(identical(other.value, value) || other.value == value)&&(identical(other.confidence, confidence) || other.confidence == confidence));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,value,confidence);
}

@override
String toString() {
    return 'DraftDate(value: $value, confidence: $confidence)';
}


}

/// @nodoc
abstract mixin class _$DraftDateCopyWith<$Res> implements $DraftDateCopyWith<$Res> {
  factory _$DraftDateCopyWith(_DraftDate value, $Res Function(_DraftDate) _then) = __$DraftDateCopyWithImpl;
@override @useResult
$Res call({
@JsonKey(includeIfNull: true) String? value, num confidence
});




}
/// @nodoc
class __$DraftDateCopyWithImpl<$Res>
    implements _$DraftDateCopyWith<$Res> {
  __$DraftDateCopyWithImpl(this._self, this._then);

  final _DraftDate _self;
  final $Res Function(_DraftDate) _then;

/// Create a copy of DraftDate
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? value = freezed,Object? confidence = null,}) {
  return _then(_DraftDate(
value: freezed == value ? _self.value : value // ignore: cast_nullable_to_non_nullable
as String?,confidence: null == confidence ? _self.confidence : confidence // ignore: cast_nullable_to_non_nullable
as num,
  ));
}


}

// dart format on
