// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'deductibility_advice.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$DeductibilityAdvice {

 DeductibilityAdviceVerdict get verdict; List<String> get reasons;@JsonKey(name: 'legal_basis')@Deprecated('This is marked as deprecated') String get legalBasis; List<String> get conditions; String get legend; DeductibilityAdviceSource get source;@JsonKey(includeIfNull: true, name: 'suggested_category_code') String? get suggestedCategoryCode; AiQuotaState get quota;/// Optional, verified legal citations. The server renders these from its selected corpus version.
@JsonKey(includeIfNull: false) List<LegalCitation>? get citations;/// Immutable legal corpus version used for this answer, or null when none is active.
@JsonKey(includeIfNull: false, name: 'corpus_version') String? get corpusVersion;/// Whether the expense appears related to the taxpayer's activity; this can only downgrade a verdict.
@JsonKey(includeIfNull: false, name: 'activity_link') ActivityLink? get activityLink;
/// Create a copy of DeductibilityAdvice
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DeductibilityAdviceCopyWith<DeductibilityAdvice> get copyWith => _$DeductibilityAdviceCopyWithImpl<DeductibilityAdvice>(this as DeductibilityAdvice, _$identity);

  /// Serializes this DeductibilityAdvice to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as DeductibilityAdvice;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DeductibilityAdvice&&(identical(other.verdict, _this.verdict) || other.verdict == _this.verdict)&&const DeepCollectionEquality().equals(other.reasons, _this.reasons)&&(identical(other.legalBasis, _this.legalBasis) || other.legalBasis == _this.legalBasis)&&const DeepCollectionEquality().equals(other.conditions, _this.conditions)&&(identical(other.legend, _this.legend) || other.legend == _this.legend)&&(identical(other.source, _this.source) || other.source == _this.source)&&(identical(other.suggestedCategoryCode, _this.suggestedCategoryCode) || other.suggestedCategoryCode == _this.suggestedCategoryCode)&&(identical(other.quota, _this.quota) || other.quota == _this.quota)&&const DeepCollectionEquality().equals(other.citations, _this.citations)&&(identical(other.corpusVersion, _this.corpusVersion) || other.corpusVersion == _this.corpusVersion)&&(identical(other.activityLink, _this.activityLink) || other.activityLink == _this.activityLink));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as DeductibilityAdvice;
  return Object.hash(runtimeType,_this.verdict,const DeepCollectionEquality().hash(_this.reasons),_this.legalBasis,const DeepCollectionEquality().hash(_this.conditions),_this.legend,_this.source,_this.suggestedCategoryCode,_this.quota,const DeepCollectionEquality().hash(_this.citations),_this.corpusVersion,_this.activityLink);
}

@override
String toString() {
  final _this = this as DeductibilityAdvice;
  return 'DeductibilityAdvice(verdict: ${_this.verdict}, reasons: ${_this.reasons}, legalBasis: ${_this.legalBasis}, conditions: ${_this.conditions}, legend: ${_this.legend}, source: ${_this.source}, suggestedCategoryCode: ${_this.suggestedCategoryCode}, quota: ${_this.quota}, citations: ${_this.citations}, corpusVersion: ${_this.corpusVersion}, activityLink: ${_this.activityLink})';
}


}

/// @nodoc
abstract mixin class $DeductibilityAdviceCopyWith<$Res>  {
  factory $DeductibilityAdviceCopyWith(DeductibilityAdvice value, $Res Function(DeductibilityAdvice) _then) = _$DeductibilityAdviceCopyWithImpl;
@useResult
$Res call({
 DeductibilityAdviceVerdict verdict, List<String> reasons,@JsonKey(name: 'legal_basis')@Deprecated('This is marked as deprecated') String legalBasis, List<String> conditions, String legend, DeductibilityAdviceSource source,@JsonKey(includeIfNull: true, name: 'suggested_category_code') String? suggestedCategoryCode, AiQuotaState quota,@JsonKey(includeIfNull: false) List<LegalCitation>? citations,@JsonKey(includeIfNull: false, name: 'corpus_version') String? corpusVersion,@JsonKey(includeIfNull: false, name: 'activity_link') ActivityLink? activityLink
});


$AiQuotaStateCopyWith<$Res> get quota;

}
/// @nodoc
class _$DeductibilityAdviceCopyWithImpl<$Res>
    implements $DeductibilityAdviceCopyWith<$Res> {
  _$DeductibilityAdviceCopyWithImpl(this._self, this._then);

  final DeductibilityAdvice _self;
  final $Res Function(DeductibilityAdvice) _then;

/// Create a copy of DeductibilityAdvice
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? verdict = null,Object? reasons = null,Object? legalBasis = null,Object? conditions = null,Object? legend = null,Object? source = null,Object? suggestedCategoryCode = freezed,Object? quota = null,Object? citations = freezed,Object? corpusVersion = freezed,Object? activityLink = freezed,}) {
  return _then(DeductibilityAdvice(
verdict: null == verdict ? _self.verdict : verdict // ignore: cast_nullable_to_non_nullable
as DeductibilityAdviceVerdict,reasons: null == reasons ? _self.reasons : reasons // ignore: cast_nullable_to_non_nullable
as List<String>,legalBasis: null == legalBasis ? _self.legalBasis : legalBasis // ignore: cast_nullable_to_non_nullable
as String,conditions: null == conditions ? _self.conditions : conditions // ignore: cast_nullable_to_non_nullable
as List<String>,legend: null == legend ? _self.legend : legend // ignore: cast_nullable_to_non_nullable
as String,source: null == source ? _self.source : source // ignore: cast_nullable_to_non_nullable
as DeductibilityAdviceSource,suggestedCategoryCode: freezed == suggestedCategoryCode ? _self.suggestedCategoryCode : suggestedCategoryCode // ignore: cast_nullable_to_non_nullable
as String?,quota: null == quota ? _self.quota : quota // ignore: cast_nullable_to_non_nullable
as AiQuotaState,citations: freezed == citations ? _self.citations : citations // ignore: cast_nullable_to_non_nullable
as List<LegalCitation>?,corpusVersion: freezed == corpusVersion ? _self.corpusVersion : corpusVersion // ignore: cast_nullable_to_non_nullable
as String?,activityLink: freezed == activityLink ? _self.activityLink : activityLink // ignore: cast_nullable_to_non_nullable
as ActivityLink?,
  ));
}
/// Create a copy of DeductibilityAdvice
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$AiQuotaStateCopyWith<$Res> get quota {
  
  return $AiQuotaStateCopyWith<$Res>(_self.quota, (value) {
    return _then(_self.copyWith(quota: value));
  });
}
}


/// Adds pattern-matching-related methods to [DeductibilityAdvice].
extension DeductibilityAdvicePatterns on DeductibilityAdvice {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _DeductibilityAdvice value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _DeductibilityAdvice() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _DeductibilityAdvice value)  $default,){
final _that = this;
switch (_that) {
case _DeductibilityAdvice():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _DeductibilityAdvice value)?  $default,){
final _that = this;
switch (_that) {
case _DeductibilityAdvice() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( DeductibilityAdviceVerdict verdict,  List<String> reasons, @JsonKey(name: 'legal_basis')@Deprecated('This is marked as deprecated')  String legalBasis,  List<String> conditions,  String legend,  DeductibilityAdviceSource source, @JsonKey(includeIfNull: true, name: 'suggested_category_code')  String? suggestedCategoryCode,  AiQuotaState quota, @JsonKey(includeIfNull: false)  List<LegalCitation>? citations, @JsonKey(includeIfNull: false, name: 'corpus_version')  String? corpusVersion, @JsonKey(includeIfNull: false, name: 'activity_link')  ActivityLink? activityLink)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _DeductibilityAdvice() when $default != null:
return $default(_that.verdict,_that.reasons,_that.legalBasis,_that.conditions,_that.legend,_that.source,_that.suggestedCategoryCode,_that.quota,_that.citations,_that.corpusVersion,_that.activityLink);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( DeductibilityAdviceVerdict verdict,  List<String> reasons, @JsonKey(name: 'legal_basis')@Deprecated('This is marked as deprecated')  String legalBasis,  List<String> conditions,  String legend,  DeductibilityAdviceSource source, @JsonKey(includeIfNull: true, name: 'suggested_category_code')  String? suggestedCategoryCode,  AiQuotaState quota, @JsonKey(includeIfNull: false)  List<LegalCitation>? citations, @JsonKey(includeIfNull: false, name: 'corpus_version')  String? corpusVersion, @JsonKey(includeIfNull: false, name: 'activity_link')  ActivityLink? activityLink)  $default,) {final _that = this;
switch (_that) {
case _DeductibilityAdvice():
return $default(_that.verdict,_that.reasons,_that.legalBasis,_that.conditions,_that.legend,_that.source,_that.suggestedCategoryCode,_that.quota,_that.citations,_that.corpusVersion,_that.activityLink);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( DeductibilityAdviceVerdict verdict,  List<String> reasons, @JsonKey(name: 'legal_basis')@Deprecated('This is marked as deprecated')  String legalBasis,  List<String> conditions,  String legend,  DeductibilityAdviceSource source, @JsonKey(includeIfNull: true, name: 'suggested_category_code')  String? suggestedCategoryCode,  AiQuotaState quota, @JsonKey(includeIfNull: false)  List<LegalCitation>? citations, @JsonKey(includeIfNull: false, name: 'corpus_version')  String? corpusVersion, @JsonKey(includeIfNull: false, name: 'activity_link')  ActivityLink? activityLink)?  $default,) {final _that = this;
switch (_that) {
case _DeductibilityAdvice() when $default != null:
return $default(_that.verdict,_that.reasons,_that.legalBasis,_that.conditions,_that.legend,_that.source,_that.suggestedCategoryCode,_that.quota,_that.citations,_that.corpusVersion,_that.activityLink);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _DeductibilityAdvice implements DeductibilityAdvice {
  const _DeductibilityAdvice({required this.verdict, required  List<String> reasons, @JsonKey(name: 'legal_basis')@Deprecated('This is marked as deprecated') required this.legalBasis, required  List<String> conditions, required this.legend, required this.source, @JsonKey(includeIfNull: true, name: 'suggested_category_code') required this.suggestedCategoryCode, required this.quota, @JsonKey(includeIfNull: false)  List<LegalCitation>? citations, @JsonKey(includeIfNull: false, name: 'corpus_version') this.corpusVersion, @JsonKey(includeIfNull: false, name: 'activity_link') this.activityLink}): _reasons = reasons,_conditions = conditions,_citations = citations;
  factory _DeductibilityAdvice.fromJson(Map<String, dynamic> json) => _$DeductibilityAdviceFromJson(json);

@override final  DeductibilityAdviceVerdict verdict;
 final  List<String> _reasons;
@override List<String> get reasons {
  if (_reasons is EqualUnmodifiableListView) return _reasons;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_reasons);
}

@override@JsonKey(name: 'legal_basis')@Deprecated('This is marked as deprecated') final  String legalBasis;
 final  List<String> _conditions;
@override List<String> get conditions {
  if (_conditions is EqualUnmodifiableListView) return _conditions;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_conditions);
}

@override final  String legend;
@override final  DeductibilityAdviceSource source;
@override@JsonKey(includeIfNull: true, name: 'suggested_category_code') final  String? suggestedCategoryCode;
@override final  AiQuotaState quota;
/// Optional, verified legal citations. The server renders these from its selected corpus version.
 final  List<LegalCitation>? _citations;
/// Optional, verified legal citations. The server renders these from its selected corpus version.
@override@JsonKey(includeIfNull: false) List<LegalCitation>? get citations {
  final value = _citations;
  if (value == null) return null;
  if (_citations is EqualUnmodifiableListView) return _citations;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(value);
}

/// Immutable legal corpus version used for this answer, or null when none is active.
@override@JsonKey(includeIfNull: false, name: 'corpus_version') final  String? corpusVersion;
/// Whether the expense appears related to the taxpayer's activity; this can only downgrade a verdict.
@override@JsonKey(includeIfNull: false, name: 'activity_link') final  ActivityLink? activityLink;

/// Create a copy of DeductibilityAdvice
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$DeductibilityAdviceCopyWith<_DeductibilityAdvice> get copyWith => __$DeductibilityAdviceCopyWithImpl<_DeductibilityAdvice>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$DeductibilityAdviceToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _DeductibilityAdvice&&(identical(other.verdict, verdict) || other.verdict == verdict)&&const DeepCollectionEquality().equals(other.reasons, _reasons)&&(identical(other.legalBasis, legalBasis) || other.legalBasis == legalBasis)&&const DeepCollectionEquality().equals(other.conditions, _conditions)&&(identical(other.legend, legend) || other.legend == legend)&&(identical(other.source, source) || other.source == source)&&(identical(other.suggestedCategoryCode, suggestedCategoryCode) || other.suggestedCategoryCode == suggestedCategoryCode)&&(identical(other.quota, quota) || other.quota == quota)&&const DeepCollectionEquality().equals(other.citations, _citations)&&(identical(other.corpusVersion, corpusVersion) || other.corpusVersion == corpusVersion)&&(identical(other.activityLink, activityLink) || other.activityLink == activityLink));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,verdict,const DeepCollectionEquality().hash(_reasons),legalBasis,const DeepCollectionEquality().hash(_conditions),legend,source,suggestedCategoryCode,quota,const DeepCollectionEquality().hash(_citations),corpusVersion,activityLink);
}

@override
String toString() {
    return 'DeductibilityAdvice(verdict: $verdict, reasons: $reasons, legalBasis: $legalBasis, conditions: $conditions, legend: $legend, source: $source, suggestedCategoryCode: $suggestedCategoryCode, quota: $quota, citations: $citations, corpusVersion: $corpusVersion, activityLink: $activityLink)';
}


}

/// @nodoc
abstract mixin class _$DeductibilityAdviceCopyWith<$Res> implements $DeductibilityAdviceCopyWith<$Res> {
  factory _$DeductibilityAdviceCopyWith(_DeductibilityAdvice value, $Res Function(_DeductibilityAdvice) _then) = __$DeductibilityAdviceCopyWithImpl;
@override @useResult
$Res call({
 DeductibilityAdviceVerdict verdict, List<String> reasons,@JsonKey(name: 'legal_basis')@Deprecated('This is marked as deprecated') String legalBasis, List<String> conditions, String legend, DeductibilityAdviceSource source,@JsonKey(includeIfNull: true, name: 'suggested_category_code') String? suggestedCategoryCode, AiQuotaState quota,@JsonKey(includeIfNull: false) List<LegalCitation>? citations,@JsonKey(includeIfNull: false, name: 'corpus_version') String? corpusVersion,@JsonKey(includeIfNull: false, name: 'activity_link') ActivityLink? activityLink
});


@override $AiQuotaStateCopyWith<$Res> get quota;

}
/// @nodoc
class __$DeductibilityAdviceCopyWithImpl<$Res>
    implements _$DeductibilityAdviceCopyWith<$Res> {
  __$DeductibilityAdviceCopyWithImpl(this._self, this._then);

  final _DeductibilityAdvice _self;
  final $Res Function(_DeductibilityAdvice) _then;

/// Create a copy of DeductibilityAdvice
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? verdict = null,Object? reasons = null,Object? legalBasis = null,Object? conditions = null,Object? legend = null,Object? source = null,Object? suggestedCategoryCode = freezed,Object? quota = null,Object? citations = freezed,Object? corpusVersion = freezed,Object? activityLink = freezed,}) {
  return _then(_DeductibilityAdvice(
verdict: null == verdict ? _self.verdict : verdict // ignore: cast_nullable_to_non_nullable
as DeductibilityAdviceVerdict,reasons: null == reasons ? _self._reasons : reasons // ignore: cast_nullable_to_non_nullable
as List<String>,legalBasis: null == legalBasis ? _self.legalBasis : legalBasis // ignore: cast_nullable_to_non_nullable
as String,conditions: null == conditions ? _self._conditions : conditions // ignore: cast_nullable_to_non_nullable
as List<String>,legend: null == legend ? _self.legend : legend // ignore: cast_nullable_to_non_nullable
as String,source: null == source ? _self.source : source // ignore: cast_nullable_to_non_nullable
as DeductibilityAdviceSource,suggestedCategoryCode: freezed == suggestedCategoryCode ? _self.suggestedCategoryCode : suggestedCategoryCode // ignore: cast_nullable_to_non_nullable
as String?,quota: null == quota ? _self.quota : quota // ignore: cast_nullable_to_non_nullable
as AiQuotaState,citations: freezed == citations ? _self._citations : citations // ignore: cast_nullable_to_non_nullable
as List<LegalCitation>?,corpusVersion: freezed == corpusVersion ? _self.corpusVersion : corpusVersion // ignore: cast_nullable_to_non_nullable
as String?,activityLink: freezed == activityLink ? _self.activityLink : activityLink // ignore: cast_nullable_to_non_nullable
as ActivityLink?,
  ));
}

/// Create a copy of DeductibilityAdvice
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
