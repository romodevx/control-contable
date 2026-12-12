// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'document_draft.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$DocumentDraft {

 DocumentDraftSource get source; DocumentDraftDirection get direction; DocumentDraftFields get fields;@JsonKey(includeIfNull: true, name: 'suggested_category_code') String? get suggestedCategoryCode; List<DocumentDraftWarning> get warnings; AiQuotaState get quota;
/// Create a copy of DocumentDraft
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DocumentDraftCopyWith<DocumentDraft> get copyWith => _$DocumentDraftCopyWithImpl<DocumentDraft>(this as DocumentDraft, _$identity);

  /// Serializes this DocumentDraft to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as DocumentDraft;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DocumentDraft&&(identical(other.source, _this.source) || other.source == _this.source)&&(identical(other.direction, _this.direction) || other.direction == _this.direction)&&(identical(other.fields, _this.fields) || other.fields == _this.fields)&&(identical(other.suggestedCategoryCode, _this.suggestedCategoryCode) || other.suggestedCategoryCode == _this.suggestedCategoryCode)&&const DeepCollectionEquality().equals(other.warnings, _this.warnings)&&(identical(other.quota, _this.quota) || other.quota == _this.quota));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as DocumentDraft;
  return Object.hash(runtimeType,_this.source,_this.direction,_this.fields,_this.suggestedCategoryCode,const DeepCollectionEquality().hash(_this.warnings),_this.quota);
}

@override
String toString() {
  final _this = this as DocumentDraft;
  return 'DocumentDraft(source: ${_this.source}, direction: ${_this.direction}, fields: ${_this.fields}, suggestedCategoryCode: ${_this.suggestedCategoryCode}, warnings: ${_this.warnings}, quota: ${_this.quota})';
}


}

/// @nodoc
abstract mixin class $DocumentDraftCopyWith<$Res>  {
  factory $DocumentDraftCopyWith(DocumentDraft value, $Res Function(DocumentDraft) _then) = _$DocumentDraftCopyWithImpl;
@useResult
$Res call({
 DocumentDraftSource source, DocumentDraftDirection direction, DocumentDraftFields fields,@JsonKey(includeIfNull: true, name: 'suggested_category_code') String? suggestedCategoryCode, List<DocumentDraftWarning> warnings, AiQuotaState quota
});


$DocumentDraftFieldsCopyWith<$Res> get fields;$AiQuotaStateCopyWith<$Res> get quota;

}
/// @nodoc
class _$DocumentDraftCopyWithImpl<$Res>
    implements $DocumentDraftCopyWith<$Res> {
  _$DocumentDraftCopyWithImpl(this._self, this._then);

  final DocumentDraft _self;
  final $Res Function(DocumentDraft) _then;

/// Create a copy of DocumentDraft
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? source = null,Object? direction = null,Object? fields = null,Object? suggestedCategoryCode = freezed,Object? warnings = null,Object? quota = null,}) {
  return _then(DocumentDraft(
source: null == source ? _self.source : source // ignore: cast_nullable_to_non_nullable
as DocumentDraftSource,direction: null == direction ? _self.direction : direction // ignore: cast_nullable_to_non_nullable
as DocumentDraftDirection,fields: null == fields ? _self.fields : fields // ignore: cast_nullable_to_non_nullable
as DocumentDraftFields,suggestedCategoryCode: freezed == suggestedCategoryCode ? _self.suggestedCategoryCode : suggestedCategoryCode // ignore: cast_nullable_to_non_nullable
as String?,warnings: null == warnings ? _self.warnings : warnings // ignore: cast_nullable_to_non_nullable
as List<DocumentDraftWarning>,quota: null == quota ? _self.quota : quota // ignore: cast_nullable_to_non_nullable
as AiQuotaState,
  ));
}
/// Create a copy of DocumentDraft
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DocumentDraftFieldsCopyWith<$Res> get fields {
  
  return $DocumentDraftFieldsCopyWith<$Res>(_self.fields, (value) {
    return _then(_self.copyWith(fields: value));
  });
}/// Create a copy of DocumentDraft
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AiQuotaStateCopyWith<$Res> get quota {
  
  return $AiQuotaStateCopyWith<$Res>(_self.quota, (value) {
    return _then(_self.copyWith(quota: value));
  });
}
}


/// Adds pattern-matching-related methods to [DocumentDraft].
extension DocumentDraftPatterns on DocumentDraft {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _DocumentDraft value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _DocumentDraft() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _DocumentDraft value)  $default,){
final _that = this;
switch (_that) {
case _DocumentDraft():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _DocumentDraft value)?  $default,){
final _that = this;
switch (_that) {
case _DocumentDraft() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( DocumentDraftSource source,  DocumentDraftDirection direction,  DocumentDraftFields fields, @JsonKey(includeIfNull: true, name: 'suggested_category_code')  String? suggestedCategoryCode,  List<DocumentDraftWarning> warnings,  AiQuotaState quota)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _DocumentDraft() when $default != null:
return $default(_that.source,_that.direction,_that.fields,_that.suggestedCategoryCode,_that.warnings,_that.quota);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( DocumentDraftSource source,  DocumentDraftDirection direction,  DocumentDraftFields fields, @JsonKey(includeIfNull: true, name: 'suggested_category_code')  String? suggestedCategoryCode,  List<DocumentDraftWarning> warnings,  AiQuotaState quota)  $default,) {final _that = this;
switch (_that) {
case _DocumentDraft():
return $default(_that.source,_that.direction,_that.fields,_that.suggestedCategoryCode,_that.warnings,_that.quota);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( DocumentDraftSource source,  DocumentDraftDirection direction,  DocumentDraftFields fields, @JsonKey(includeIfNull: true, name: 'suggested_category_code')  String? suggestedCategoryCode,  List<DocumentDraftWarning> warnings,  AiQuotaState quota)?  $default,) {final _that = this;
switch (_that) {
case _DocumentDraft() when $default != null:
return $default(_that.source,_that.direction,_that.fields,_that.suggestedCategoryCode,_that.warnings,_that.quota);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _DocumentDraft implements DocumentDraft {
  const _DocumentDraft({required this.source, required this.direction, required this.fields, @JsonKey(includeIfNull: true, name: 'suggested_category_code') required this.suggestedCategoryCode, required  List<DocumentDraftWarning> warnings, required this.quota}): _warnings = warnings;
  factory _DocumentDraft.fromJson(Map<String, dynamic> json) => _$DocumentDraftFromJson(json);

@override final  DocumentDraftSource source;
@override final  DocumentDraftDirection direction;
@override final  DocumentDraftFields fields;
@override@JsonKey(includeIfNull: true, name: 'suggested_category_code') final  String? suggestedCategoryCode;
 final  List<DocumentDraftWarning> _warnings;
@override List<DocumentDraftWarning> get warnings {
  if (_warnings is EqualUnmodifiableListView) return _warnings;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_warnings);
}

@override final  AiQuotaState quota;

/// Create a copy of DocumentDraft
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$DocumentDraftCopyWith<_DocumentDraft> get copyWith => __$DocumentDraftCopyWithImpl<_DocumentDraft>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$DocumentDraftToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _DocumentDraft&&(identical(other.source, source) || other.source == source)&&(identical(other.direction, direction) || other.direction == direction)&&(identical(other.fields, fields) || other.fields == fields)&&(identical(other.suggestedCategoryCode, suggestedCategoryCode) || other.suggestedCategoryCode == suggestedCategoryCode)&&const DeepCollectionEquality().equals(other.warnings, _warnings)&&(identical(other.quota, quota) || other.quota == quota));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,source,direction,fields,suggestedCategoryCode,const DeepCollectionEquality().hash(_warnings),quota);
}

@override
String toString() {
    return 'DocumentDraft(source: $source, direction: $direction, fields: $fields, suggestedCategoryCode: $suggestedCategoryCode, warnings: $warnings, quota: $quota)';
}


}

/// @nodoc
abstract mixin class _$DocumentDraftCopyWith<$Res> implements $DocumentDraftCopyWith<$Res> {
  factory _$DocumentDraftCopyWith(_DocumentDraft value, $Res Function(_DocumentDraft) _then) = __$DocumentDraftCopyWithImpl;
@override @useResult
$Res call({
 DocumentDraftSource source, DocumentDraftDirection direction, DocumentDraftFields fields,@JsonKey(includeIfNull: true, name: 'suggested_category_code') String? suggestedCategoryCode, List<DocumentDraftWarning> warnings, AiQuotaState quota
});


@override $DocumentDraftFieldsCopyWith<$Res> get fields;@override $AiQuotaStateCopyWith<$Res> get quota;

}
/// @nodoc
class __$DocumentDraftCopyWithImpl<$Res>
    implements _$DocumentDraftCopyWith<$Res> {
  __$DocumentDraftCopyWithImpl(this._self, this._then);

  final _DocumentDraft _self;
  final $Res Function(_DocumentDraft) _then;

/// Create a copy of DocumentDraft
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? source = null,Object? direction = null,Object? fields = null,Object? suggestedCategoryCode = freezed,Object? warnings = null,Object? quota = null,}) {
  return _then(_DocumentDraft(
source: null == source ? _self.source : source // ignore: cast_nullable_to_non_nullable
as DocumentDraftSource,direction: null == direction ? _self.direction : direction // ignore: cast_nullable_to_non_nullable
as DocumentDraftDirection,fields: null == fields ? _self.fields : fields // ignore: cast_nullable_to_non_nullable
as DocumentDraftFields,suggestedCategoryCode: freezed == suggestedCategoryCode ? _self.suggestedCategoryCode : suggestedCategoryCode // ignore: cast_nullable_to_non_nullable
as String?,warnings: null == warnings ? _self._warnings : warnings // ignore: cast_nullable_to_non_nullable
as List<DocumentDraftWarning>,quota: null == quota ? _self.quota : quota // ignore: cast_nullable_to_non_nullable
as AiQuotaState,
  ));
}

/// Create a copy of DocumentDraft
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DocumentDraftFieldsCopyWith<$Res> get fields {
  
  return $DocumentDraftFieldsCopyWith<$Res>(_self.fields, (value) {
    return _then(_self.copyWith(fields: value));
  });
}/// Create a copy of DocumentDraft
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AiQuotaStateCopyWith<$Res> get quota {
  
  return $AiQuotaStateCopyWith<$Res>(_self.quota, (value) {
    return _then(_self.copyWith(quota: value));
  });
}
}

// dart format on
