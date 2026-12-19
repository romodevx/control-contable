// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'ai_quota_state.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$AiQuotaState {

 int get used; int get limit;@JsonKey(includeIfNull: true, name: 'resets_at') DateTime? get resetsAt;@JsonKey(name: 'upgrade_required') bool get upgradeRequired;
/// Create a copy of AiQuotaState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AiQuotaStateCopyWith<AiQuotaState> get copyWith => _$AiQuotaStateCopyWithImpl<AiQuotaState>(this as AiQuotaState, _$identity);

  /// Serializes this AiQuotaState to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as AiQuotaState;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AiQuotaState&&(identical(other.used, _this.used) || other.used == _this.used)&&(identical(other.limit, _this.limit) || other.limit == _this.limit)&&(identical(other.resetsAt, _this.resetsAt) || other.resetsAt == _this.resetsAt)&&(identical(other.upgradeRequired, _this.upgradeRequired) || other.upgradeRequired == _this.upgradeRequired));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as AiQuotaState;
  return Object.hash(runtimeType,_this.used,_this.limit,_this.resetsAt,_this.upgradeRequired);
}

@override
String toString() {
  final _this = this as AiQuotaState;
  return 'AiQuotaState(used: ${_this.used}, limit: ${_this.limit}, resetsAt: ${_this.resetsAt}, upgradeRequired: ${_this.upgradeRequired})';
}


}

/// @nodoc
abstract mixin class $AiQuotaStateCopyWith<$Res>  {
  factory $AiQuotaStateCopyWith(AiQuotaState value, $Res Function(AiQuotaState) _then) = _$AiQuotaStateCopyWithImpl;
@useResult
$Res call({
 int used, int limit,@JsonKey(includeIfNull: true, name: 'resets_at') DateTime? resetsAt,@JsonKey(name: 'upgrade_required') bool upgradeRequired
});




}
/// @nodoc
class _$AiQuotaStateCopyWithImpl<$Res>
    implements $AiQuotaStateCopyWith<$Res> {
  _$AiQuotaStateCopyWithImpl(this._self, this._then);

  final AiQuotaState _self;
  final $Res Function(AiQuotaState) _then;

/// Create a copy of AiQuotaState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? used = null,Object? limit = null,Object? resetsAt = freezed,Object? upgradeRequired = null,}) {
  return _then(AiQuotaState(
used: null == used ? _self.used : used // ignore: cast_nullable_to_non_nullable
as int,limit: null == limit ? _self.limit : limit // ignore: cast_nullable_to_non_nullable
as int,resetsAt: freezed == resetsAt ? _self.resetsAt : resetsAt // ignore: cast_nullable_to_non_nullable
as DateTime?,upgradeRequired: null == upgradeRequired ? _self.upgradeRequired : upgradeRequired // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [AiQuotaState].
extension AiQuotaStatePatterns on AiQuotaState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AiQuotaState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AiQuotaState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AiQuotaState value)  $default,){
final _that = this;
switch (_that) {
case _AiQuotaState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AiQuotaState value)?  $default,){
final _that = this;
switch (_that) {
case _AiQuotaState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( int used,  int limit, @JsonKey(includeIfNull: true, name: 'resets_at')  DateTime? resetsAt, @JsonKey(name: 'upgrade_required')  bool upgradeRequired)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AiQuotaState() when $default != null:
return $default(_that.used,_that.limit,_that.resetsAt,_that.upgradeRequired);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( int used,  int limit, @JsonKey(includeIfNull: true, name: 'resets_at')  DateTime? resetsAt, @JsonKey(name: 'upgrade_required')  bool upgradeRequired)  $default,) {final _that = this;
switch (_that) {
case _AiQuotaState():
return $default(_that.used,_that.limit,_that.resetsAt,_that.upgradeRequired);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( int used,  int limit, @JsonKey(includeIfNull: true, name: 'resets_at')  DateTime? resetsAt, @JsonKey(name: 'upgrade_required')  bool upgradeRequired)?  $default,) {final _that = this;
switch (_that) {
case _AiQuotaState() when $default != null:
return $default(_that.used,_that.limit,_that.resetsAt,_that.upgradeRequired);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _AiQuotaState implements AiQuotaState {
  const _AiQuotaState({required this.used, required this.limit, @JsonKey(includeIfNull: true, name: 'resets_at') required this.resetsAt, @JsonKey(name: 'upgrade_required') required this.upgradeRequired});
  factory _AiQuotaState.fromJson(Map<String, dynamic> json) => _$AiQuotaStateFromJson(json);

@override final  int used;
@override final  int limit;
@override@JsonKey(includeIfNull: true, name: 'resets_at') final  DateTime? resetsAt;
@override@JsonKey(name: 'upgrade_required') final  bool upgradeRequired;

/// Create a copy of AiQuotaState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AiQuotaStateCopyWith<_AiQuotaState> get copyWith => __$AiQuotaStateCopyWithImpl<_AiQuotaState>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$AiQuotaStateToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _AiQuotaState&&(identical(other.used, used) || other.used == used)&&(identical(other.limit, limit) || other.limit == limit)&&(identical(other.resetsAt, resetsAt) || other.resetsAt == resetsAt)&&(identical(other.upgradeRequired, upgradeRequired) || other.upgradeRequired == upgradeRequired));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,used,limit,resetsAt,upgradeRequired);
}

@override
String toString() {
    return 'AiQuotaState(used: $used, limit: $limit, resetsAt: $resetsAt, upgradeRequired: $upgradeRequired)';
}


}

/// @nodoc
abstract mixin class _$AiQuotaStateCopyWith<$Res> implements $AiQuotaStateCopyWith<$Res> {
  factory _$AiQuotaStateCopyWith(_AiQuotaState value, $Res Function(_AiQuotaState) _then) = __$AiQuotaStateCopyWithImpl;
@override @useResult
$Res call({
 int used, int limit,@JsonKey(includeIfNull: true, name: 'resets_at') DateTime? resetsAt,@JsonKey(name: 'upgrade_required') bool upgradeRequired
});




}
/// @nodoc
class __$AiQuotaStateCopyWithImpl<$Res>
    implements _$AiQuotaStateCopyWith<$Res> {
  __$AiQuotaStateCopyWithImpl(this._self, this._then);

  final _AiQuotaState _self;
  final $Res Function(_AiQuotaState) _then;

/// Create a copy of AiQuotaState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? used = null,Object? limit = null,Object? resetsAt = freezed,Object? upgradeRequired = null,}) {
  return _then(_AiQuotaState(
used: null == used ? _self.used : used // ignore: cast_nullable_to_non_nullable
as int,limit: null == limit ? _self.limit : limit // ignore: cast_nullable_to_non_nullable
as int,resetsAt: freezed == resetsAt ? _self.resetsAt : resetsAt // ignore: cast_nullable_to_non_nullable
as DateTime?,upgradeRequired: null == upgradeRequired ? _self.upgradeRequired : upgradeRequired // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

// dart format on
