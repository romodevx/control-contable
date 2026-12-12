// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'document_draft_warning.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$DocumentDraftWarning {

 WarningCode get code;/// Safe to show; never contains an RFC.
 String get message;/// Same dotted naming as `FieldError.field`.
@JsonKey(includeIfNull: false) String? get field;
/// Create a copy of DocumentDraftWarning
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DocumentDraftWarningCopyWith<DocumentDraftWarning> get copyWith => _$DocumentDraftWarningCopyWithImpl<DocumentDraftWarning>(this as DocumentDraftWarning, _$identity);

  /// Serializes this DocumentDraftWarning to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as DocumentDraftWarning;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DocumentDraftWarning&&(identical(other.code, _this.code) || other.code == _this.code)&&(identical(other.message, _this.message) || other.message == _this.message)&&(identical(other.field, _this.field) || other.field == _this.field));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as DocumentDraftWarning;
  return Object.hash(runtimeType,_this.code,_this.message,_this.field);
}

@override
String toString() {
  final _this = this as DocumentDraftWarning;
  return 'DocumentDraftWarning(code: ${_this.code}, message: ${_this.message}, field: ${_this.field})';
}


}

/// @nodoc
abstract mixin class $DocumentDraftWarningCopyWith<$Res>  {
  factory $DocumentDraftWarningCopyWith(DocumentDraftWarning value, $Res Function(DocumentDraftWarning) _then) = _$DocumentDraftWarningCopyWithImpl;
@useResult
$Res call({
 WarningCode code, String message,@JsonKey(includeIfNull: false) String? field
});




}
/// @nodoc
class _$DocumentDraftWarningCopyWithImpl<$Res>
    implements $DocumentDraftWarningCopyWith<$Res> {
  _$DocumentDraftWarningCopyWithImpl(this._self, this._then);

  final DocumentDraftWarning _self;
  final $Res Function(DocumentDraftWarning) _then;

/// Create a copy of DocumentDraftWarning
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? code = null,Object? message = null,Object? field = freezed,}) {
  return _then(DocumentDraftWarning(
code: null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as WarningCode,message: null == message ? _self.message : message // ignore: cast_nullable_to_non_nullable
as String,field: freezed == field ? _self.field : field // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [DocumentDraftWarning].
extension DocumentDraftWarningPatterns on DocumentDraftWarning {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _DocumentDraftWarning value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _DocumentDraftWarning() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _DocumentDraftWarning value)  $default,){
final _that = this;
switch (_that) {
case _DocumentDraftWarning():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _DocumentDraftWarning value)?  $default,){
final _that = this;
switch (_that) {
case _DocumentDraftWarning() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( WarningCode code,  String message, @JsonKey(includeIfNull: false)  String? field)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _DocumentDraftWarning() when $default != null:
return $default(_that.code,_that.message,_that.field);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( WarningCode code,  String message, @JsonKey(includeIfNull: false)  String? field)  $default,) {final _that = this;
switch (_that) {
case _DocumentDraftWarning():
return $default(_that.code,_that.message,_that.field);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( WarningCode code,  String message, @JsonKey(includeIfNull: false)  String? field)?  $default,) {final _that = this;
switch (_that) {
case _DocumentDraftWarning() when $default != null:
return $default(_that.code,_that.message,_that.field);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _DocumentDraftWarning implements DocumentDraftWarning {
  const _DocumentDraftWarning({required this.code, required this.message, @JsonKey(includeIfNull: false) this.field});
  factory _DocumentDraftWarning.fromJson(Map<String, dynamic> json) => _$DocumentDraftWarningFromJson(json);

@override final  WarningCode code;
/// Safe to show; never contains an RFC.
@override final  String message;
/// Same dotted naming as `FieldError.field`.
@override@JsonKey(includeIfNull: false) final  String? field;

/// Create a copy of DocumentDraftWarning
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$DocumentDraftWarningCopyWith<_DocumentDraftWarning> get copyWith => __$DocumentDraftWarningCopyWithImpl<_DocumentDraftWarning>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$DocumentDraftWarningToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _DocumentDraftWarning&&(identical(other.code, code) || other.code == code)&&(identical(other.message, message) || other.message == message)&&(identical(other.field, field) || other.field == field));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,code,message,field);
}

@override
String toString() {
    return 'DocumentDraftWarning(code: $code, message: $message, field: $field)';
}


}

/// @nodoc
abstract mixin class _$DocumentDraftWarningCopyWith<$Res> implements $DocumentDraftWarningCopyWith<$Res> {
  factory _$DocumentDraftWarningCopyWith(_DocumentDraftWarning value, $Res Function(_DocumentDraftWarning) _then) = __$DocumentDraftWarningCopyWithImpl;
@override @useResult
$Res call({
 WarningCode code, String message,@JsonKey(includeIfNull: false) String? field
});




}
/// @nodoc
class __$DocumentDraftWarningCopyWithImpl<$Res>
    implements _$DocumentDraftWarningCopyWith<$Res> {
  __$DocumentDraftWarningCopyWithImpl(this._self, this._then);

  final _DocumentDraftWarning _self;
  final $Res Function(_DocumentDraftWarning) _then;

/// Create a copy of DocumentDraftWarning
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? code = null,Object? message = null,Object? field = freezed,}) {
  return _then(_DocumentDraftWarning(
code: null == code ? _self.code : code // ignore: cast_nullable_to_non_nullable
as WarningCode,message: null == message ? _self.message : message // ignore: cast_nullable_to_non_nullable
as String,field: freezed == field ? _self.field : field // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
