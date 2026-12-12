// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'ai_consent_state.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$AiConsentState {

@JsonKey(name: 'current_version') String get currentVersion;/// True when the caller accepted current_version.
 bool get accepted;
/// Create a copy of AiConsentState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AiConsentStateCopyWith<AiConsentState> get copyWith => _$AiConsentStateCopyWithImpl<AiConsentState>(this as AiConsentState, _$identity);

  /// Serializes this AiConsentState to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as AiConsentState;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AiConsentState&&(identical(other.currentVersion, _this.currentVersion) || other.currentVersion == _this.currentVersion)&&(identical(other.accepted, _this.accepted) || other.accepted == _this.accepted));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as AiConsentState;
  return Object.hash(runtimeType,_this.currentVersion,_this.accepted);
}

@override
String toString() {
  final _this = this as AiConsentState;
  return 'AiConsentState(currentVersion: ${_this.currentVersion}, accepted: ${_this.accepted})';
}


}

/// @nodoc
abstract mixin class $AiConsentStateCopyWith<$Res>  {
  factory $AiConsentStateCopyWith(AiConsentState value, $Res Function(AiConsentState) _then) = _$AiConsentStateCopyWithImpl;
@useResult
$Res call({
@JsonKey(name: 'current_version') String currentVersion, bool accepted
});




}
/// @nodoc
class _$AiConsentStateCopyWithImpl<$Res>
    implements $AiConsentStateCopyWith<$Res> {
  _$AiConsentStateCopyWithImpl(this._self, this._then);

  final AiConsentState _self;
  final $Res Function(AiConsentState) _then;

/// Create a copy of AiConsentState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? currentVersion = null,Object? accepted = null,}) {
  return _then(AiConsentState(
currentVersion: null == currentVersion ? _self.currentVersion : currentVersion // ignore: cast_nullable_to_non_nullable
as String,accepted: null == accepted ? _self.accepted : accepted // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

}


/// Adds pattern-matching-related methods to [AiConsentState].
extension AiConsentStatePatterns on AiConsentState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AiConsentState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AiConsentState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AiConsentState value)  $default,){
final _that = this;
switch (_that) {
case _AiConsentState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AiConsentState value)?  $default,){
final _that = this;
switch (_that) {
case _AiConsentState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function(@JsonKey(name: 'current_version')  String currentVersion,  bool accepted)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AiConsentState() when $default != null:
return $default(_that.currentVersion,_that.accepted);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function(@JsonKey(name: 'current_version')  String currentVersion,  bool accepted)  $default,) {final _that = this;
switch (_that) {
case _AiConsentState():
return $default(_that.currentVersion,_that.accepted);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function(@JsonKey(name: 'current_version')  String currentVersion,  bool accepted)?  $default,) {final _that = this;
switch (_that) {
case _AiConsentState() when $default != null:
return $default(_that.currentVersion,_that.accepted);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _AiConsentState implements AiConsentState {
  const _AiConsentState({@JsonKey(name: 'current_version') required this.currentVersion, required this.accepted});
  factory _AiConsentState.fromJson(Map<String, dynamic> json) => _$AiConsentStateFromJson(json);

@override@JsonKey(name: 'current_version') final  String currentVersion;
/// True when the caller accepted current_version.
@override final  bool accepted;

/// Create a copy of AiConsentState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AiConsentStateCopyWith<_AiConsentState> get copyWith => __$AiConsentStateCopyWithImpl<_AiConsentState>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$AiConsentStateToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _AiConsentState&&(identical(other.currentVersion, currentVersion) || other.currentVersion == currentVersion)&&(identical(other.accepted, accepted) || other.accepted == accepted));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,currentVersion,accepted);
}

@override
String toString() {
    return 'AiConsentState(currentVersion: $currentVersion, accepted: $accepted)';
}


}

/// @nodoc
abstract mixin class _$AiConsentStateCopyWith<$Res> implements $AiConsentStateCopyWith<$Res> {
  factory _$AiConsentStateCopyWith(_AiConsentState value, $Res Function(_AiConsentState) _then) = __$AiConsentStateCopyWithImpl;
@override @useResult
$Res call({
@JsonKey(name: 'current_version') String currentVersion, bool accepted
});




}
/// @nodoc
class __$AiConsentStateCopyWithImpl<$Res>
    implements _$AiConsentStateCopyWith<$Res> {
  __$AiConsentStateCopyWithImpl(this._self, this._then);

  final _AiConsentState _self;
  final $Res Function(_AiConsentState) _then;

/// Create a copy of AiConsentState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? currentVersion = null,Object? accepted = null,}) {
  return _then(_AiConsentState(
currentVersion: null == currentVersion ? _self.currentVersion : currentVersion // ignore: cast_nullable_to_non_nullable
as String,accepted: null == accepted ? _self.accepted : accepted // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}


}

// dart format on
