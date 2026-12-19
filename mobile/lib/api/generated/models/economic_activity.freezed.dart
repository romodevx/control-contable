// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'economic_activity.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$EconomicActivity {

 EconomicActivityCode get code; String get description; String get group; String get subgroup;
/// Create a copy of EconomicActivity
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$EconomicActivityCopyWith<EconomicActivity> get copyWith => _$EconomicActivityCopyWithImpl<EconomicActivity>(this as EconomicActivity, _$identity);

  /// Serializes this EconomicActivity to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as EconomicActivity;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is EconomicActivity&&(identical(other.code, _this.code) || other.code == _this.code)&&(identical(other.description, _this.description) || other.description == _this.description)&&(identical(other.group, _this.group) || other.group == _this.group)&&(identical(other.subgroup, _this.subgroup) || other.subgroup == _this.subgroup));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as EconomicActivity;
  return Object.hash(runtimeType,_this.code,_this.description,_this.group,_this.subgroup);
}

@override
String toString() {
  final _this = this as EconomicActivity;
  return 'EconomicActivity(code: ${_this.code}, description: ${_this.description}, group: ${_this.group}, subgroup: ${_this.subgroup})';
}


}

/// @nodoc
abstract mixin class $EconomicActivityCopyWith<$Res>  {
  factory $EconomicActivityCopyWith(EconomicActivity value, $Res Function(EconomicActivity) _then) = _$EconomicActivityCopyWithImpl;
@useResult
$Res call({
 EconomicActivityCode code, String description, String group, String subgroup
});




}
/// @nodoc
class _$EconomicActivityCopyWithImpl<$Res>
    implements $EconomicActivityCopyWith<$Res> {
  _$EconomicActivityCopyWithImpl(this._self, this._then);

  final EconomicActivity _self;
  final $Res Function(EconomicActivity) _then;

/// Create a copy of EconomicActivity
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? code = null,Object? description = null,Object? group = null,Object? subgroup = null,}) {
  return _then(EconomicActivity(
code: null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as EconomicActivityCode,description: null == description ? _self.description : description // ignore: cast_nullable_to_non_nullable
as String,group: null == group ? _self.group : group // ignore: cast_nullable_to_non_nullable
as String,subgroup: null == subgroup ? _self.subgroup : subgroup // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [EconomicActivity].
extension EconomicActivityPatterns on EconomicActivity {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _EconomicActivity value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _EconomicActivity() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _EconomicActivity value)  $default,){
final _that = this;
switch (_that) {
case _EconomicActivity():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _EconomicActivity value)?  $default,){
final _that = this;
switch (_that) {
case _EconomicActivity() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( EconomicActivityCode code,  String description,  String group,  String subgroup)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _EconomicActivity() when $default != null:
return $default(_that.code,_that.description,_that.group,_that.subgroup);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( EconomicActivityCode code,  String description,  String group,  String subgroup)  $default,) {final _that = this;
switch (_that) {
case _EconomicActivity():
return $default(_that.code,_that.description,_that.group,_that.subgroup);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( EconomicActivityCode code,  String description,  String group,  String subgroup)?  $default,) {final _that = this;
switch (_that) {
case _EconomicActivity() when $default != null:
return $default(_that.code,_that.description,_that.group,_that.subgroup);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _EconomicActivity implements EconomicActivity {
  const _EconomicActivity({required this.code, required this.description, required this.group, required this.subgroup});
  factory _EconomicActivity.fromJson(Map<String, dynamic> json) => _$EconomicActivityFromJson(json);

@override final  EconomicActivityCode code;
@override final  String description;
@override final  String group;
@override final  String subgroup;

/// Create a copy of EconomicActivity
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$EconomicActivityCopyWith<_EconomicActivity> get copyWith => __$EconomicActivityCopyWithImpl<_EconomicActivity>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$EconomicActivityToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _EconomicActivity&&(identical(other.code, code) || other.code == code)&&(identical(other.description, description) || other.description == description)&&(identical(other.group, group) || other.group == group)&&(identical(other.subgroup, subgroup) || other.subgroup == subgroup));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,code,description,group,subgroup);
}

@override
String toString() {
    return 'EconomicActivity(code: $code, description: $description, group: $group, subgroup: $subgroup)';
}


}

/// @nodoc
abstract mixin class _$EconomicActivityCopyWith<$Res> implements $EconomicActivityCopyWith<$Res> {
  factory _$EconomicActivityCopyWith(_EconomicActivity value, $Res Function(_EconomicActivity) _then) = __$EconomicActivityCopyWithImpl;
@override @useResult
$Res call({
 EconomicActivityCode code, String description, String group, String subgroup
});




}
/// @nodoc
class __$EconomicActivityCopyWithImpl<$Res>
    implements _$EconomicActivityCopyWith<$Res> {
  __$EconomicActivityCopyWithImpl(this._self, this._then);

  final _EconomicActivity _self;
  final $Res Function(_EconomicActivity) _then;

/// Create a copy of EconomicActivity
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? code = null,Object? description = null,Object? group = null,Object? subgroup = null,}) {
  return _then(_EconomicActivity(
code: null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as EconomicActivityCode,description: null == description ? _self.description : description // ignore: cast_nullable_to_non_nullable
as String,group: null == group ? _self.group : group // ignore: cast_nullable_to_non_nullable
as String,subgroup: null == subgroup ? _self.subgroup : subgroup // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
