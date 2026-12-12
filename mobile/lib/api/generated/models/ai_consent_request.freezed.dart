// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'ai_consent_request.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$AiConsentRequest {

/// Opaque notice identifier checked against the configured current version; clients do not author it.
 String get version;
/// Create a copy of AiConsentRequest
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AiConsentRequestCopyWith<AiConsentRequest> get copyWith => _$AiConsentRequestCopyWithImpl<AiConsentRequest>(this as AiConsentRequest, _$identity);

  /// Serializes this AiConsentRequest to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as AiConsentRequest;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AiConsentRequest&&(identical(other.version, _this.version) || other.version == _this.version));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as AiConsentRequest;
  return Object.hash(runtimeType,_this.version);
}

@override
String toString() {
  final _this = this as AiConsentRequest;
  return 'AiConsentRequest(version: ${_this.version})';
}


}

/// @nodoc
abstract mixin class $AiConsentRequestCopyWith<$Res>  {
  factory $AiConsentRequestCopyWith(AiConsentRequest value, $Res Function(AiConsentRequest) _then) = _$AiConsentRequestCopyWithImpl;
@useResult
$Res call({
 String version
});




}
/// @nodoc
class _$AiConsentRequestCopyWithImpl<$Res>
    implements $AiConsentRequestCopyWith<$Res> {
  _$AiConsentRequestCopyWithImpl(this._self, this._then);

  final AiConsentRequest _self;
  final $Res Function(AiConsentRequest) _then;

/// Create a copy of AiConsentRequest
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? version = null,}) {
  return _then(AiConsentRequest(
version: null == version ? _self.version : version // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [AiConsentRequest].
extension AiConsentRequestPatterns on AiConsentRequest {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AiConsentRequest value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AiConsentRequest() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AiConsentRequest value)  $default,){
final _that = this;
switch (_that) {
case _AiConsentRequest():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AiConsentRequest value)?  $default,){
final _that = this;
switch (_that) {
case _AiConsentRequest() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String version)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AiConsentRequest() when $default != null:
return $default(_that.version);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String version)  $default,) {final _that = this;
switch (_that) {
case _AiConsentRequest():
return $default(_that.version);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String version)?  $default,) {final _that = this;
switch (_that) {
case _AiConsentRequest() when $default != null:
return $default(_that.version);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _AiConsentRequest implements AiConsentRequest {
  const _AiConsentRequest({required this.version});
  factory _AiConsentRequest.fromJson(Map<String, dynamic> json) => _$AiConsentRequestFromJson(json);

/// Opaque notice identifier checked against the configured current version; clients do not author it.
@override final  String version;

/// Create a copy of AiConsentRequest
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AiConsentRequestCopyWith<_AiConsentRequest> get copyWith => __$AiConsentRequestCopyWithImpl<_AiConsentRequest>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$AiConsentRequestToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _AiConsentRequest&&(identical(other.version, version) || other.version == version));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,version);
}

@override
String toString() {
    return 'AiConsentRequest(version: $version)';
}


}

/// @nodoc
abstract mixin class _$AiConsentRequestCopyWith<$Res> implements $AiConsentRequestCopyWith<$Res> {
  factory _$AiConsentRequestCopyWith(_AiConsentRequest value, $Res Function(_AiConsentRequest) _then) = __$AiConsentRequestCopyWithImpl;
@override @useResult
$Res call({
 String version
});




}
/// @nodoc
class __$AiConsentRequestCopyWithImpl<$Res>
    implements _$AiConsentRequestCopyWith<$Res> {
  __$AiConsentRequestCopyWithImpl(this._self, this._then);

  final _AiConsentRequest _self;
  final $Res Function(_AiConsentRequest) _then;

/// Create a copy of AiConsentRequest
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? version = null,}) {
  return _then(_AiConsentRequest(
version: null == version ? _self.version : version // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
