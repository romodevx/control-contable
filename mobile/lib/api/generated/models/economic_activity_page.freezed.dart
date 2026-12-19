// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'economic_activity_page.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$EconomicActivityPage {

 List<EconomicActivity> get items;@JsonKey(includeIfNull: true, name: 'next_cursor') String? get nextCursor;
/// Create a copy of EconomicActivityPage
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$EconomicActivityPageCopyWith<EconomicActivityPage> get copyWith => _$EconomicActivityPageCopyWithImpl<EconomicActivityPage>(this as EconomicActivityPage, _$identity);

  /// Serializes this EconomicActivityPage to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as EconomicActivityPage;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is EconomicActivityPage&&const DeepCollectionEquality().equals(other.items, _this.items)&&(identical(other.nextCursor, _this.nextCursor) || other.nextCursor == _this.nextCursor));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as EconomicActivityPage;
  return Object.hash(runtimeType,const DeepCollectionEquality().hash(_this.items),_this.nextCursor);
}

@override
String toString() {
  final _this = this as EconomicActivityPage;
  return 'EconomicActivityPage(items: ${_this.items}, nextCursor: ${_this.nextCursor})';
}


}

/// @nodoc
abstract mixin class $EconomicActivityPageCopyWith<$Res>  {
  factory $EconomicActivityPageCopyWith(EconomicActivityPage value, $Res Function(EconomicActivityPage) _then) = _$EconomicActivityPageCopyWithImpl;
@useResult
$Res call({
 List<EconomicActivity> items,@JsonKey(includeIfNull: true, name: 'next_cursor') String? nextCursor
});




}
/// @nodoc
class _$EconomicActivityPageCopyWithImpl<$Res>
    implements $EconomicActivityPageCopyWith<$Res> {
  _$EconomicActivityPageCopyWithImpl(this._self, this._then);

  final EconomicActivityPage _self;
  final $Res Function(EconomicActivityPage) _then;

/// Create a copy of EconomicActivityPage
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? items = null,Object? nextCursor = freezed,}) {
  return _then(EconomicActivityPage(
items: null == items ? _self.items : items // ignore: cast_nullable_to_non_nullable
as List<EconomicActivity>,nextCursor: freezed == nextCursor ? _self.nextCursor : nextCursor // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [EconomicActivityPage].
extension EconomicActivityPagePatterns on EconomicActivityPage {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _EconomicActivityPage value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _EconomicActivityPage() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _EconomicActivityPage value)  $default,){
final _that = this;
switch (_that) {
case _EconomicActivityPage():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _EconomicActivityPage value)?  $default,){
final _that = this;
switch (_that) {
case _EconomicActivityPage() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( List<EconomicActivity> items, @JsonKey(includeIfNull: true, name: 'next_cursor')  String? nextCursor)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _EconomicActivityPage() when $default != null:
return $default(_that.items,_that.nextCursor);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( List<EconomicActivity> items, @JsonKey(includeIfNull: true, name: 'next_cursor')  String? nextCursor)  $default,) {final _that = this;
switch (_that) {
case _EconomicActivityPage():
return $default(_that.items,_that.nextCursor);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( List<EconomicActivity> items, @JsonKey(includeIfNull: true, name: 'next_cursor')  String? nextCursor)?  $default,) {final _that = this;
switch (_that) {
case _EconomicActivityPage() when $default != null:
return $default(_that.items,_that.nextCursor);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _EconomicActivityPage implements EconomicActivityPage {
  const _EconomicActivityPage({required  List<EconomicActivity> items, @JsonKey(includeIfNull: true, name: 'next_cursor') required this.nextCursor}): _items = items;
  factory _EconomicActivityPage.fromJson(Map<String, dynamic> json) => _$EconomicActivityPageFromJson(json);

 final  List<EconomicActivity> _items;
@override List<EconomicActivity> get items {
  if (_items is EqualUnmodifiableListView) return _items;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_items);
}

@override@JsonKey(includeIfNull: true, name: 'next_cursor') final  String? nextCursor;

/// Create a copy of EconomicActivityPage
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$EconomicActivityPageCopyWith<_EconomicActivityPage> get copyWith => __$EconomicActivityPageCopyWithImpl<_EconomicActivityPage>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$EconomicActivityPageToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _EconomicActivityPage&&const DeepCollectionEquality().equals(other.items, _items)&&(identical(other.nextCursor, nextCursor) || other.nextCursor == nextCursor));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,const DeepCollectionEquality().hash(_items),nextCursor);
}

@override
String toString() {
    return 'EconomicActivityPage(items: $items, nextCursor: $nextCursor)';
}


}

/// @nodoc
abstract mixin class _$EconomicActivityPageCopyWith<$Res> implements $EconomicActivityPageCopyWith<$Res> {
  factory _$EconomicActivityPageCopyWith(_EconomicActivityPage value, $Res Function(_EconomicActivityPage) _then) = __$EconomicActivityPageCopyWithImpl;
@override @useResult
$Res call({
 List<EconomicActivity> items,@JsonKey(includeIfNull: true, name: 'next_cursor') String? nextCursor
});




}
/// @nodoc
class __$EconomicActivityPageCopyWithImpl<$Res>
    implements _$EconomicActivityPageCopyWith<$Res> {
  __$EconomicActivityPageCopyWithImpl(this._self, this._then);

  final _EconomicActivityPage _self;
  final $Res Function(_EconomicActivityPage) _then;

/// Create a copy of EconomicActivityPage
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? items = null,Object? nextCursor = freezed,}) {
  return _then(_EconomicActivityPage(
items: null == items ? _self._items : items // ignore: cast_nullable_to_non_nullable
as List<EconomicActivity>,nextCursor: freezed == nextCursor ? _self.nextCursor : nextCursor // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
