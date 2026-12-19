// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'economic_activity_suggestions.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$EconomicActivitySuggestions {

 List<EconomicActivitySuggestion> get suggestions;
/// Create a copy of EconomicActivitySuggestions
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$EconomicActivitySuggestionsCopyWith<EconomicActivitySuggestions> get copyWith => _$EconomicActivitySuggestionsCopyWithImpl<EconomicActivitySuggestions>(this as EconomicActivitySuggestions, _$identity);

  /// Serializes this EconomicActivitySuggestions to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as EconomicActivitySuggestions;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is EconomicActivitySuggestions&&const DeepCollectionEquality().equals(other.suggestions, _this.suggestions));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as EconomicActivitySuggestions;
  return Object.hash(runtimeType,const DeepCollectionEquality().hash(_this.suggestions));
}

@override
String toString() {
  final _this = this as EconomicActivitySuggestions;
  return 'EconomicActivitySuggestions(suggestions: ${_this.suggestions})';
}


}

/// @nodoc
abstract mixin class $EconomicActivitySuggestionsCopyWith<$Res>  {
  factory $EconomicActivitySuggestionsCopyWith(EconomicActivitySuggestions value, $Res Function(EconomicActivitySuggestions) _then) = _$EconomicActivitySuggestionsCopyWithImpl;
@useResult
$Res call({
 List<EconomicActivitySuggestion> suggestions
});




}
/// @nodoc
class _$EconomicActivitySuggestionsCopyWithImpl<$Res>
    implements $EconomicActivitySuggestionsCopyWith<$Res> {
  _$EconomicActivitySuggestionsCopyWithImpl(this._self, this._then);

  final EconomicActivitySuggestions _self;
  final $Res Function(EconomicActivitySuggestions) _then;

/// Create a copy of EconomicActivitySuggestions
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? suggestions = null,}) {
  return _then(EconomicActivitySuggestions(
suggestions: null == suggestions ? _self.suggestions : suggestions // ignore: cast_nullable_to_non_nullable
as List<EconomicActivitySuggestion>,
  ));
}

}


/// Adds pattern-matching-related methods to [EconomicActivitySuggestions].
extension EconomicActivitySuggestionsPatterns on EconomicActivitySuggestions {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _EconomicActivitySuggestions value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _EconomicActivitySuggestions() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _EconomicActivitySuggestions value)  $default,){
final _that = this;
switch (_that) {
case _EconomicActivitySuggestions():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _EconomicActivitySuggestions value)?  $default,){
final _that = this;
switch (_that) {
case _EconomicActivitySuggestions() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( List<EconomicActivitySuggestion> suggestions)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _EconomicActivitySuggestions() when $default != null:
return $default(_that.suggestions);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( List<EconomicActivitySuggestion> suggestions)  $default,) {final _that = this;
switch (_that) {
case _EconomicActivitySuggestions():
return $default(_that.suggestions);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( List<EconomicActivitySuggestion> suggestions)?  $default,) {final _that = this;
switch (_that) {
case _EconomicActivitySuggestions() when $default != null:
return $default(_that.suggestions);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _EconomicActivitySuggestions implements EconomicActivitySuggestions {
  const _EconomicActivitySuggestions({required  List<EconomicActivitySuggestion> suggestions}): _suggestions = suggestions;
  factory _EconomicActivitySuggestions.fromJson(Map<String, dynamic> json) => _$EconomicActivitySuggestionsFromJson(json);

 final  List<EconomicActivitySuggestion> _suggestions;
@override List<EconomicActivitySuggestion> get suggestions {
  if (_suggestions is EqualUnmodifiableListView) return _suggestions;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_suggestions);
}


/// Create a copy of EconomicActivitySuggestions
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$EconomicActivitySuggestionsCopyWith<_EconomicActivitySuggestions> get copyWith => __$EconomicActivitySuggestionsCopyWithImpl<_EconomicActivitySuggestions>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$EconomicActivitySuggestionsToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _EconomicActivitySuggestions&&const DeepCollectionEquality().equals(other.suggestions, _suggestions));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_suggestions));
}

@override
String toString() {
    return 'EconomicActivitySuggestions(suggestions: $suggestions)';
}


}

/// @nodoc
abstract mixin class _$EconomicActivitySuggestionsCopyWith<$Res> implements $EconomicActivitySuggestionsCopyWith<$Res> {
  factory _$EconomicActivitySuggestionsCopyWith(_EconomicActivitySuggestions value, $Res Function(_EconomicActivitySuggestions) _then) = __$EconomicActivitySuggestionsCopyWithImpl;
@override @useResult
$Res call({
 List<EconomicActivitySuggestion> suggestions
});




}
/// @nodoc
class __$EconomicActivitySuggestionsCopyWithImpl<$Res>
    implements _$EconomicActivitySuggestionsCopyWith<$Res> {
  __$EconomicActivitySuggestionsCopyWithImpl(this._self, this._then);

  final _EconomicActivitySuggestions _self;
  final $Res Function(_EconomicActivitySuggestions) _then;

/// Create a copy of EconomicActivitySuggestions
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? suggestions = null,}) {
  return _then(_EconomicActivitySuggestions(
suggestions: null == suggestions ? _self._suggestions : suggestions // ignore: cast_nullable_to_non_nullable
as List<EconomicActivitySuggestion>,
  ));
}


}

// dart format on
