// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'ai_quota.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$AiQuota {

 AiQuotaCounter get scans; AiQuotaCounter get advice;/// The caller's access level (P0 access policy); `trial` has lifetime limits, `pro`/`comp` monthly limits, `read_only` limit 0.
@JsonKey(name: 'access_level') AccessLevel get accessLevel;@JsonKey(includeIfNull: true, name: 'resets_at') DateTime? get resetsAt;@JsonKey(name: 'upgrade_required') bool get upgradeRequired; AiConsentState get consent;
/// Create a copy of AiQuota
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$AiQuotaCopyWith<AiQuota> get copyWith => _$AiQuotaCopyWithImpl<AiQuota>(this as AiQuota, _$identity);

  /// Serializes this AiQuota to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as AiQuota;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is AiQuota&&(identical(other.scans, _this.scans) || other.scans == _this.scans)&&(identical(other.advice, _this.advice) || other.advice == _this.advice)&&(identical(other.accessLevel, _this.accessLevel) || other.accessLevel == _this.accessLevel)&&(identical(other.resetsAt, _this.resetsAt) || other.resetsAt == _this.resetsAt)&&(identical(other.upgradeRequired, _this.upgradeRequired) || other.upgradeRequired == _this.upgradeRequired)&&(identical(other.consent, _this.consent) || other.consent == _this.consent));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as AiQuota;
  return Object.hash(runtimeType,_this.scans,_this.advice,_this.accessLevel,_this.resetsAt,_this.upgradeRequired,_this.consent);
}

@override
String toString() {
  final _this = this as AiQuota;
  return 'AiQuota(scans: ${_this.scans}, advice: ${_this.advice}, accessLevel: ${_this.accessLevel}, resetsAt: ${_this.resetsAt}, upgradeRequired: ${_this.upgradeRequired}, consent: ${_this.consent})';
}


}

/// @nodoc
abstract mixin class $AiQuotaCopyWith<$Res>  {
  factory $AiQuotaCopyWith(AiQuota value, $Res Function(AiQuota) _then) = _$AiQuotaCopyWithImpl;
@useResult
$Res call({
 AiQuotaCounter scans, AiQuotaCounter advice,@JsonKey(name: 'access_level') AccessLevel accessLevel,@JsonKey(includeIfNull: true, name: 'resets_at') DateTime? resetsAt,@JsonKey(name: 'upgrade_required') bool upgradeRequired, AiConsentState consent
});


$AiQuotaCounterCopyWith<$Res> get scans;$AiQuotaCounterCopyWith<$Res> get advice;$AiConsentStateCopyWith<$Res> get consent;

}
/// @nodoc
class _$AiQuotaCopyWithImpl<$Res>
    implements $AiQuotaCopyWith<$Res> {
  _$AiQuotaCopyWithImpl(this._self, this._then);

  final AiQuota _self;
  final $Res Function(AiQuota) _then;

/// Create a copy of AiQuota
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? scans = null,Object? advice = null,Object? accessLevel = null,Object? resetsAt = freezed,Object? upgradeRequired = null,Object? consent = null,}) {
  return _then(AiQuota(
scans: null == scans ? _self.scans : scans // ignore: cast_nullable_to_non_nullable
as AiQuotaCounter,advice: null == advice ? _self.advice : advice // ignore: cast_nullable_to_non_nullable
as AiQuotaCounter,accessLevel: null == accessLevel ? _self.accessLevel : accessLevel // ignore: cast_nullable_to_non_nullable
as AccessLevel,resetsAt: freezed == resetsAt ? _self.resetsAt : resetsAt // ignore: cast_nullable_to_non_nullable
as DateTime?,upgradeRequired: null == upgradeRequired ? _self.upgradeRequired : upgradeRequired // ignore: cast_nullable_to_non_nullable
as bool,consent: null == consent ? _self.consent : consent // ignore: cast_nullable_to_non_nullable
as AiConsentState,
  ));
}
/// Create a copy of AiQuota
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AiQuotaCounterCopyWith<$Res> get scans {
  
  return $AiQuotaCounterCopyWith<$Res>(_self.scans, (value) {
    return _then(_self.copyWith(scans: value));
  });
}/// Create a copy of AiQuota
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AiQuotaCounterCopyWith<$Res> get advice {
  
  return $AiQuotaCounterCopyWith<$Res>(_self.advice, (value) {
    return _then(_self.copyWith(advice: value));
  });
}/// Create a copy of AiQuota
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AiConsentStateCopyWith<$Res> get consent {
  
  return $AiConsentStateCopyWith<$Res>(_self.consent, (value) {
    return _then(_self.copyWith(consent: value));
  });
}
}


/// Adds pattern-matching-related methods to [AiQuota].
extension AiQuotaPatterns on AiQuota {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _AiQuota value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _AiQuota() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _AiQuota value)  $default,){
final _that = this;
switch (_that) {
case _AiQuota():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _AiQuota value)?  $default,){
final _that = this;
switch (_that) {
case _AiQuota() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( AiQuotaCounter scans,  AiQuotaCounter advice, @JsonKey(name: 'access_level')  AccessLevel accessLevel, @JsonKey(includeIfNull: true, name: 'resets_at')  DateTime? resetsAt, @JsonKey(name: 'upgrade_required')  bool upgradeRequired,  AiConsentState consent)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _AiQuota() when $default != null:
return $default(_that.scans,_that.advice,_that.accessLevel,_that.resetsAt,_that.upgradeRequired,_that.consent);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( AiQuotaCounter scans,  AiQuotaCounter advice, @JsonKey(name: 'access_level')  AccessLevel accessLevel, @JsonKey(includeIfNull: true, name: 'resets_at')  DateTime? resetsAt, @JsonKey(name: 'upgrade_required')  bool upgradeRequired,  AiConsentState consent)  $default,) {final _that = this;
switch (_that) {
case _AiQuota():
return $default(_that.scans,_that.advice,_that.accessLevel,_that.resetsAt,_that.upgradeRequired,_that.consent);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( AiQuotaCounter scans,  AiQuotaCounter advice, @JsonKey(name: 'access_level')  AccessLevel accessLevel, @JsonKey(includeIfNull: true, name: 'resets_at')  DateTime? resetsAt, @JsonKey(name: 'upgrade_required')  bool upgradeRequired,  AiConsentState consent)?  $default,) {final _that = this;
switch (_that) {
case _AiQuota() when $default != null:
return $default(_that.scans,_that.advice,_that.accessLevel,_that.resetsAt,_that.upgradeRequired,_that.consent);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _AiQuota implements AiQuota {
  const _AiQuota({required this.scans, required this.advice, @JsonKey(name: 'access_level') required this.accessLevel, @JsonKey(includeIfNull: true, name: 'resets_at') required this.resetsAt, @JsonKey(name: 'upgrade_required') required this.upgradeRequired, required this.consent});
  factory _AiQuota.fromJson(Map<String, dynamic> json) => _$AiQuotaFromJson(json);

@override final  AiQuotaCounter scans;
@override final  AiQuotaCounter advice;
/// The caller's access level (P0 access policy); `trial` has lifetime limits, `pro`/`comp` monthly limits, `read_only` limit 0.
@override@JsonKey(name: 'access_level') final  AccessLevel accessLevel;
@override@JsonKey(includeIfNull: true, name: 'resets_at') final  DateTime? resetsAt;
@override@JsonKey(name: 'upgrade_required') final  bool upgradeRequired;
@override final  AiConsentState consent;

/// Create a copy of AiQuota
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$AiQuotaCopyWith<_AiQuota> get copyWith => __$AiQuotaCopyWithImpl<_AiQuota>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$AiQuotaToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _AiQuota&&(identical(other.scans, scans) || other.scans == scans)&&(identical(other.advice, advice) || other.advice == advice)&&(identical(other.accessLevel, accessLevel) || other.accessLevel == accessLevel)&&(identical(other.resetsAt, resetsAt) || other.resetsAt == resetsAt)&&(identical(other.upgradeRequired, upgradeRequired) || other.upgradeRequired == upgradeRequired)&&(identical(other.consent, consent) || other.consent == consent));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,scans,advice,accessLevel,resetsAt,upgradeRequired,consent);
}

@override
String toString() {
    return 'AiQuota(scans: $scans, advice: $advice, accessLevel: $accessLevel, resetsAt: $resetsAt, upgradeRequired: $upgradeRequired, consent: $consent)';
}


}

/// @nodoc
abstract mixin class _$AiQuotaCopyWith<$Res> implements $AiQuotaCopyWith<$Res> {
  factory _$AiQuotaCopyWith(_AiQuota value, $Res Function(_AiQuota) _then) = __$AiQuotaCopyWithImpl;
@override @useResult
$Res call({
 AiQuotaCounter scans, AiQuotaCounter advice,@JsonKey(name: 'access_level') AccessLevel accessLevel,@JsonKey(includeIfNull: true, name: 'resets_at') DateTime? resetsAt,@JsonKey(name: 'upgrade_required') bool upgradeRequired, AiConsentState consent
});


@override $AiQuotaCounterCopyWith<$Res> get scans;@override $AiQuotaCounterCopyWith<$Res> get advice;@override $AiConsentStateCopyWith<$Res> get consent;

}
/// @nodoc
class __$AiQuotaCopyWithImpl<$Res>
    implements _$AiQuotaCopyWith<$Res> {
  __$AiQuotaCopyWithImpl(this._self, this._then);

  final _AiQuota _self;
  final $Res Function(_AiQuota) _then;

/// Create a copy of AiQuota
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? scans = null,Object? advice = null,Object? accessLevel = null,Object? resetsAt = freezed,Object? upgradeRequired = null,Object? consent = null,}) {
  return _then(_AiQuota(
scans: null == scans ? _self.scans : scans // ignore: cast_nullable_to_non_nullable
as AiQuotaCounter,advice: null == advice ? _self.advice : advice // ignore: cast_nullable_to_non_nullable
as AiQuotaCounter,accessLevel: null == accessLevel ? _self.accessLevel : accessLevel // ignore: cast_nullable_to_non_nullable
as AccessLevel,resetsAt: freezed == resetsAt ? _self.resetsAt : resetsAt // ignore: cast_nullable_to_non_nullable
as DateTime?,upgradeRequired: null == upgradeRequired ? _self.upgradeRequired : upgradeRequired // ignore: cast_nullable_to_non_nullable
as bool,consent: null == consent ? _self.consent : consent // ignore: cast_nullable_to_non_nullable
as AiConsentState,
  ));
}

/// Create a copy of AiQuota
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AiQuotaCounterCopyWith<$Res> get scans {
  
  return $AiQuotaCounterCopyWith<$Res>(_self.scans, (value) {
    return _then(_self.copyWith(scans: value));
  });
}/// Create a copy of AiQuota
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AiQuotaCounterCopyWith<$Res> get advice {
  
  return $AiQuotaCounterCopyWith<$Res>(_self.advice, (value) {
    return _then(_self.copyWith(advice: value));
  });
}/// Create a copy of AiQuota
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AiConsentStateCopyWith<$Res> get consent {
  
  return $AiConsentStateCopyWith<$Res>(_self.consent, (value) {
    return _then(_self.copyWith(consent: value));
  });
}
}

// dart format on
