// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'ai_quota_counter.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$AiQuotaCounter {

 int get used; int get limit;
/// Create a copy of AiQuotaCounter
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AiQuotaCounterCopyWith<AiQuotaCounter> get copyWith => _$AiQuotaCounterCopyWithImpl<AiQuotaCounter>(this as AiQuotaCounter, _$identity);

  /// Serializes this AiQuotaCounter to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as AiQuotaCounter;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AiQuotaCounter&&(identical(other.used, _this.used) || other.used == _this.used)&&(identical(other.limit, _this.limit) || other.limit == _this.limit));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as AiQuotaCounter;
  return Object.hash(runtimeType,_this.used,_this.limit);
}

@override
String toString() {
  final _this = this as AiQuotaCounter;
  return 'AiQuotaCounter(used: ${_this.used}, limit: ${_this.limit})';
}


}

/// @nodoc
abstract mixin class $AiQuotaCounterCopyWith<$Res>  {
  factory $AiQuotaCounterCopyWith(AiQuotaCounter value, $Res Function(AiQuotaCounter) _then) = _$AiQuotaCounterCopyWithImpl;
@useResult
$Res call({
 int used, int limit
});




}
/// @nodoc
class _$AiQuotaCounterCopyWithImpl<$Res>
    implements $AiQuotaCounterCopyWith<$Res> {
  _$AiQuotaCounterCopyWithImpl(this._self, this._then);

  final AiQuotaCounter _self;
  final $Res Function(AiQuotaCounter) _then;

/// Create a copy of AiQuotaCounter
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? used = null,Object? limit = null,}) {
  return _then(AiQuotaCounter(
used: null == used ? _self.used : used // ignore: cast_nullable_to_non_nullable
as int,limit: null == limit ? _self.limit : limit // ignore: cast_nullable_to_non_nullable
as int,
  ));
}

}


/// Adds pattern-matching-related methods to [AiQuotaCounter].
extension AiQuotaCounterPatterns on AiQuotaCounter {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AiQuotaCounter value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AiQuotaCounter() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AiQuotaCounter value)  $default,){
final _that = this;
switch (_that) {
case _AiQuotaCounter():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AiQuotaCounter value)?  $default,){
final _that = this;
switch (_that) {
case _AiQuotaCounter() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( int used,  int limit)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AiQuotaCounter() when $default != null:
return $default(_that.used,_that.limit);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( int used,  int limit)  $default,) {final _that = this;
switch (_that) {
case _AiQuotaCounter():
return $default(_that.used,_that.limit);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( int used,  int limit)?  $default,) {final _that = this;
switch (_that) {
case _AiQuotaCounter() when $default != null:
return $default(_that.used,_that.limit);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _AiQuotaCounter implements AiQuotaCounter {
  const _AiQuotaCounter({required this.used, required this.limit});
  factory _AiQuotaCounter.fromJson(Map<String, dynamic> json) => _$AiQuotaCounterFromJson(json);

@override final  int used;
@override final  int limit;

/// Create a copy of AiQuotaCounter
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AiQuotaCounterCopyWith<_AiQuotaCounter> get copyWith => __$AiQuotaCounterCopyWithImpl<_AiQuotaCounter>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$AiQuotaCounterToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _AiQuotaCounter&&(identical(other.used, used) || other.used == used)&&(identical(other.limit, limit) || other.limit == limit));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,used,limit);
}

@override
String toString() {
    return 'AiQuotaCounter(used: $used, limit: $limit)';
}


}

/// @nodoc
abstract mixin class _$AiQuotaCounterCopyWith<$Res> implements $AiQuotaCounterCopyWith<$Res> {
  factory _$AiQuotaCounterCopyWith(_AiQuotaCounter value, $Res Function(_AiQuotaCounter) _then) = __$AiQuotaCounterCopyWithImpl;
@override @useResult
$Res call({
 int used, int limit
});




}
/// @nodoc
class __$AiQuotaCounterCopyWithImpl<$Res>
    implements _$AiQuotaCounterCopyWith<$Res> {
  __$AiQuotaCounterCopyWithImpl(this._self, this._then);

  final _AiQuotaCounter _self;
  final $Res Function(_AiQuotaCounter) _then;

/// Create a copy of AiQuotaCounter
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? used = null,Object? limit = null,}) {
  return _then(_AiQuotaCounter(
used: null == used ? _self.used : used // ignore: cast_nullable_to_non_nullable
as int,limit: null == limit ? _self.limit : limit // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

// dart format on
