// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'legal_citation.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$LegalCitation {

 String get id; LegalDocumentCode get document; String get reference; String get excerpt;@JsonKey(name: 'official_url') String get officialUrl;@JsonKey(name: 'published_on') String get publishedOn; LegalCitationOrigin get origin;
/// Create a copy of LegalCitation
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$LegalCitationCopyWith<LegalCitation> get copyWith => _$LegalCitationCopyWithImpl<LegalCitation>(this as LegalCitation, _$identity);

  /// Serializes this LegalCitation to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as LegalCitation;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is LegalCitation&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.document, _this.document) || other.document == _this.document)&&(identical(other.reference, _this.reference) || other.reference == _this.reference)&&(identical(other.excerpt, _this.excerpt) || other.excerpt == _this.excerpt)&&(identical(other.officialUrl, _this.officialUrl) || other.officialUrl == _this.officialUrl)&&(identical(other.publishedOn, _this.publishedOn) || other.publishedOn == _this.publishedOn)&&(identical(other.origin, _this.origin) || other.origin == _this.origin));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as LegalCitation;
  return Object.hash(runtimeType,_this.id,_this.document,_this.reference,_this.excerpt,_this.officialUrl,_this.publishedOn,_this.origin);
}

@override
String toString() {
  final _this = this as LegalCitation;
  return 'LegalCitation(id: ${_this.id}, document: ${_this.document}, reference: ${_this.reference}, excerpt: ${_this.excerpt}, officialUrl: ${_this.officialUrl}, publishedOn: ${_this.publishedOn}, origin: ${_this.origin})';
}


}

/// @nodoc
abstract mixin class $LegalCitationCopyWith<$Res>  {
  factory $LegalCitationCopyWith(LegalCitation value, $Res Function(LegalCitation) _then) = _$LegalCitationCopyWithImpl;
@useResult
$Res call({
 String id, LegalDocumentCode document, String reference, String excerpt,@JsonKey(name: 'official_url') String officialUrl,@JsonKey(name: 'published_on') String publishedOn, LegalCitationOrigin origin
});




}
/// @nodoc
class _$LegalCitationCopyWithImpl<$Res>
    implements $LegalCitationCopyWith<$Res> {
  _$LegalCitationCopyWithImpl(this._self, this._then);

  final LegalCitation _self;
  final $Res Function(LegalCitation) _then;

/// Create a copy of LegalCitation
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? document = null,Object? reference = null,Object? excerpt = null,Object? officialUrl = null,Object? publishedOn = null,Object? origin = null,}) {
  return _then(LegalCitation(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,document: null == document ? _self.document : document // ignore: cast_nullable_to_non_nullable
as LegalDocumentCode,reference: null == reference ? _self.reference : reference // ignore: cast_nullable_to_non_nullable
as String,excerpt: null == excerpt ? _self.excerpt : excerpt // ignore: cast_nullable_to_non_nullable
as String,officialUrl: null == officialUrl ? _self.officialUrl : officialUrl // ignore: cast_nullable_to_non_nullable
as String,publishedOn: null == publishedOn ? _self.publishedOn : publishedOn // ignore: cast_nullable_to_non_nullable
as String,origin: null == origin ? _self.origin : origin // ignore: cast_nullable_to_non_nullable
as LegalCitationOrigin,
  ));
}

}


/// Adds pattern-matching-related methods to [LegalCitation].
extension LegalCitationPatterns on LegalCitation {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _LegalCitation value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _LegalCitation() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _LegalCitation value)  $default,){
final _that = this;
switch (_that) {
case _LegalCitation():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _LegalCitation value)?  $default,){
final _that = this;
switch (_that) {
case _LegalCitation() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  LegalDocumentCode document,  String reference,  String excerpt, @JsonKey(name: 'official_url')  String officialUrl, @JsonKey(name: 'published_on')  String publishedOn,  LegalCitationOrigin origin)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _LegalCitation() when $default != null:
return $default(_that.id,_that.document,_that.reference,_that.excerpt,_that.officialUrl,_that.publishedOn,_that.origin);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  LegalDocumentCode document,  String reference,  String excerpt, @JsonKey(name: 'official_url')  String officialUrl, @JsonKey(name: 'published_on')  String publishedOn,  LegalCitationOrigin origin)  $default,) {final _that = this;
switch (_that) {
case _LegalCitation():
return $default(_that.id,_that.document,_that.reference,_that.excerpt,_that.officialUrl,_that.publishedOn,_that.origin);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  LegalDocumentCode document,  String reference,  String excerpt, @JsonKey(name: 'official_url')  String officialUrl, @JsonKey(name: 'published_on')  String publishedOn,  LegalCitationOrigin origin)?  $default,) {final _that = this;
switch (_that) {
case _LegalCitation() when $default != null:
return $default(_that.id,_that.document,_that.reference,_that.excerpt,_that.officialUrl,_that.publishedOn,_that.origin);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _LegalCitation implements LegalCitation {
  const _LegalCitation({required this.id, required this.document, required this.reference, required this.excerpt, @JsonKey(name: 'official_url') required this.officialUrl, @JsonKey(name: 'published_on') required this.publishedOn, required this.origin});
  factory _LegalCitation.fromJson(Map<String, dynamic> json) => _$LegalCitationFromJson(json);

@override final  String id;
@override final  LegalDocumentCode document;
@override final  String reference;
@override final  String excerpt;
@override@JsonKey(name: 'official_url') final  String officialUrl;
@override@JsonKey(name: 'published_on') final  String publishedOn;
@override final  LegalCitationOrigin origin;

/// Create a copy of LegalCitation
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$LegalCitationCopyWith<_LegalCitation> get copyWith => __$LegalCitationCopyWithImpl<_LegalCitation>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$LegalCitationToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _LegalCitation&&(identical(other.id, id) || other.id == id)&&(identical(other.document, document) || other.document == document)&&(identical(other.reference, reference) || other.reference == reference)&&(identical(other.excerpt, excerpt) || other.excerpt == excerpt)&&(identical(other.officialUrl, officialUrl) || other.officialUrl == officialUrl)&&(identical(other.publishedOn, publishedOn) || other.publishedOn == publishedOn)&&(identical(other.origin, origin) || other.origin == origin));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,document,reference,excerpt,officialUrl,publishedOn,origin);
}

@override
String toString() {
    return 'LegalCitation(id: $id, document: $document, reference: $reference, excerpt: $excerpt, officialUrl: $officialUrl, publishedOn: $publishedOn, origin: $origin)';
}


}

/// @nodoc
abstract mixin class _$LegalCitationCopyWith<$Res> implements $LegalCitationCopyWith<$Res> {
  factory _$LegalCitationCopyWith(_LegalCitation value, $Res Function(_LegalCitation) _then) = __$LegalCitationCopyWithImpl;
@override @useResult
$Res call({
 String id, LegalDocumentCode document, String reference, String excerpt,@JsonKey(name: 'official_url') String officialUrl,@JsonKey(name: 'published_on') String publishedOn, LegalCitationOrigin origin
});




}
/// @nodoc
class __$LegalCitationCopyWithImpl<$Res>
    implements _$LegalCitationCopyWith<$Res> {
  __$LegalCitationCopyWithImpl(this._self, this._then);

  final _LegalCitation _self;
  final $Res Function(_LegalCitation) _then;

/// Create a copy of LegalCitation
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? document = null,Object? reference = null,Object? excerpt = null,Object? officialUrl = null,Object? publishedOn = null,Object? origin = null,}) {
  return _then(_LegalCitation(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,document: null == document ? _self.document : document // ignore: cast_nullable_to_non_nullable
as LegalDocumentCode,reference: null == reference ? _self.reference : reference // ignore: cast_nullable_to_non_nullable
as String,excerpt: null == excerpt ? _self.excerpt : excerpt // ignore: cast_nullable_to_non_nullable
as String,officialUrl: null == officialUrl ? _self.officialUrl : officialUrl // ignore: cast_nullable_to_non_nullable
as String,publishedOn: null == publishedOn ? _self.publishedOn : publishedOn // ignore: cast_nullable_to_non_nullable
as String,origin: null == origin ? _self.origin : origin // ignore: cast_nullable_to_non_nullable
as LegalCitationOrigin,
  ));
}


}

// dart format on
