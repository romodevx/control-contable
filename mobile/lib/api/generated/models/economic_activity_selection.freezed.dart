// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'economic_activity_selection.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$EconomicActivitySelection {

 EconomicActivityCode get code;/// Short user-confirmed label; trimmed and NFC-normalized. Control, format (including zero-width or bidi controls), line and paragraph separators answer `400 validation_failed` with field code `invisible_characters`. Raw giro free text is never stored.
 String get label;
/// Create a copy of EconomicActivitySelection
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$EconomicActivitySelectionCopyWith<EconomicActivitySelection> get copyWith => _$EconomicActivitySelectionCopyWithImpl<EconomicActivitySelection>(this as EconomicActivitySelection, _$identity);

  /// Serializes this EconomicActivitySelection to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as EconomicActivitySelection;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is EconomicActivitySelection&&(identical(other.code, _this.code) || other.code == _this.code)&&(identical(other.label, _this.label) || other.label == _this.label));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as EconomicActivitySelection;
  return Object.hash(runtimeType,_this.code,_this.label);
}

@override
String toString() {
  final _this = this as EconomicActivitySelection;
  return 'EconomicActivitySelection(code: ${_this.code}, label: ${_this.label})';
}


}

/// @nodoc
abstract mixin class $EconomicActivitySelectionCopyWith<$Res>  {
  factory $EconomicActivitySelectionCopyWith(EconomicActivitySelection value, $Res Function(EconomicActivitySelection) _then) = _$EconomicActivitySelectionCopyWithImpl;
@useResult
$Res call({
 EconomicActivityCode code, String label
});




}
/// @nodoc
class _$EconomicActivitySelectionCopyWithImpl<$Res>
    implements $EconomicActivitySelectionCopyWith<$Res> {
  _$EconomicActivitySelectionCopyWithImpl(this._self, this._then);

  final EconomicActivitySelection _self;
  final $Res Function(EconomicActivitySelection) _then;

/// Create a copy of EconomicActivitySelection
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? code = null,Object? label = null,}) {
  return _then(EconomicActivitySelection(
code: null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as EconomicActivityCode,label: null == label ? _self.label : label // ignore: cast_nullable_to_non_nullable
as String,
  ));
}

}


/// Adds pattern-matching-related methods to [EconomicActivitySelection].
extension EconomicActivitySelectionPatterns on EconomicActivitySelection {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _EconomicActivitySelection value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _EconomicActivitySelection() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _EconomicActivitySelection value)  $default,){
final _that = this;
switch (_that) {
case _EconomicActivitySelection():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _EconomicActivitySelection value)?  $default,){
final _that = this;
switch (_that) {
case _EconomicActivitySelection() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( EconomicActivityCode code,  String label)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _EconomicActivitySelection() when $default != null:
return $default(_that.code,_that.label);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( EconomicActivityCode code,  String label)  $default,) {final _that = this;
switch (_that) {
case _EconomicActivitySelection():
return $default(_that.code,_that.label);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( EconomicActivityCode code,  String label)?  $default,) {final _that = this;
switch (_that) {
case _EconomicActivitySelection() when $default != null:
return $default(_that.code,_that.label);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _EconomicActivitySelection implements EconomicActivitySelection {
  const _EconomicActivitySelection({required this.code, required this.label});
  factory _EconomicActivitySelection.fromJson(Map<String, dynamic> json) => _$EconomicActivitySelectionFromJson(json);

@override final  EconomicActivityCode code;
/// Short user-confirmed label; trimmed and NFC-normalized. Control, format (including zero-width or bidi controls), line and paragraph separators answer `400 validation_failed` with field code `invisible_characters`. Raw giro free text is never stored.
@override final  String label;

/// Create a copy of EconomicActivitySelection
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$EconomicActivitySelectionCopyWith<_EconomicActivitySelection> get copyWith => __$EconomicActivitySelectionCopyWithImpl<_EconomicActivitySelection>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$EconomicActivitySelectionToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _EconomicActivitySelection&&(identical(other.code, code) || other.code == code)&&(identical(other.label, label) || other.label == label));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,code,label);
}

@override
String toString() {
    return 'EconomicActivitySelection(code: $code, label: $label)';
}


}

/// @nodoc
abstract mixin class _$EconomicActivitySelectionCopyWith<$Res> implements $EconomicActivitySelectionCopyWith<$Res> {
  factory _$EconomicActivitySelectionCopyWith(_EconomicActivitySelection value, $Res Function(_EconomicActivitySelection) _then) = __$EconomicActivitySelectionCopyWithImpl;
@override @useResult
$Res call({
 EconomicActivityCode code, String label
});




}
/// @nodoc
class __$EconomicActivitySelectionCopyWithImpl<$Res>
    implements _$EconomicActivitySelectionCopyWith<$Res> {
  __$EconomicActivitySelectionCopyWithImpl(this._self, this._then);

  final _EconomicActivitySelection _self;
  final $Res Function(_EconomicActivitySelection) _then;

/// Create a copy of EconomicActivitySelection
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? code = null,Object? label = null,}) {
  return _then(_EconomicActivitySelection(
code: null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as EconomicActivityCode,label: null == label ? _self.label : label // ignore: cast_nullable_to_non_nullable
as String,
  ));
}


}

// dart format on
