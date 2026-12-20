// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'event.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$Event {

 String get id; String get type;@JsonKey(name: 'event_timestamp_ms') int get eventTimestampMs;@JsonKey(includeIfNull: false, name: 'app_user_id') String? get appUserId;@JsonKey(includeIfNull: false, name: 'original_app_user_id') String? get originalAppUserId;@JsonKey(includeIfNull: false) List<String>? get aliases;@JsonKey(includeIfNull: false, name: 'transferred_from') List<String>? get transferredFrom;@JsonKey(includeIfNull: false, name: 'transferred_to') List<String>? get transferredTo;@JsonKey(includeIfNull: false, name: 'product_id') String? get productId;@JsonKey(includeIfNull: false, name: 'entitlement_ids') List<String>? get entitlementIds;@JsonKey(includeIfNull: false) Environment? get environment;@JsonKey(includeIfNull: false) String? get store;@JsonKey(includeIfNull: false, name: 'period_type') String? get periodType;@JsonKey(includeIfNull: false, name: 'cancel_reason') String? get cancelReason;@JsonKey(includeIfNull: false, name: 'expiration_reason') String? get expirationReason;@JsonKey(includeIfNull: false, name: 'expiration_at_ms') int? get expirationAtMs;@JsonKey(includeIfNull: false, name: 'purchased_at_ms') int? get purchasedAtMs;@JsonKey(includeIfNull: false, name: 'grace_period_expiration_at_ms') int? get gracePeriodExpirationAtMs;
/// Create a copy of Event
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$EventCopyWith<Event> get copyWith => _$EventCopyWithImpl<Event>(this as Event, _$identity);

  /// Serializes this Event to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as Event;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Event&&(identical(other.id, _this.id) || other.id == _this.id)&&(identical(other.type, _this.type) || other.type == _this.type)&&(identical(other.eventTimestampMs, _this.eventTimestampMs) || other.eventTimestampMs == _this.eventTimestampMs)&&(identical(other.appUserId, _this.appUserId) || other.appUserId == _this.appUserId)&&(identical(other.originalAppUserId, _this.originalAppUserId) || other.originalAppUserId == _this.originalAppUserId)&&const DeepCollectionEquality().equals(other.aliases, _this.aliases)&&const DeepCollectionEquality().equals(other.transferredFrom, _this.transferredFrom)&&const DeepCollectionEquality().equals(other.transferredTo, _this.transferredTo)&&(identical(other.productId, _this.productId) || other.productId == _this.productId)&&const DeepCollectionEquality().equals(other.entitlementIds, _this.entitlementIds)&&(identical(other.environment, _this.environment) || other.environment == _this.environment)&&(identical(other.store, _this.store) || other.store == _this.store)&&(identical(other.periodType, _this.periodType) || other.periodType == _this.periodType)&&(identical(other.cancelReason, _this.cancelReason) || other.cancelReason == _this.cancelReason)&&(identical(other.expirationReason, _this.expirationReason) || other.expirationReason == _this.expirationReason)&&(identical(other.expirationAtMs, _this.expirationAtMs) || other.expirationAtMs == _this.expirationAtMs)&&(identical(other.purchasedAtMs, _this.purchasedAtMs) || other.purchasedAtMs == _this.purchasedAtMs)&&(identical(other.gracePeriodExpirationAtMs, _this.gracePeriodExpirationAtMs) || other.gracePeriodExpirationAtMs == _this.gracePeriodExpirationAtMs));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as Event;
  return Object.hash(runtimeType,_this.id,_this.type,_this.eventTimestampMs,_this.appUserId,_this.originalAppUserId,const DeepCollectionEquality().hash(_this.aliases),const DeepCollectionEquality().hash(_this.transferredFrom),const DeepCollectionEquality().hash(_this.transferredTo),_this.productId,const DeepCollectionEquality().hash(_this.entitlementIds),_this.environment,_this.store,_this.periodType,_this.cancelReason,_this.expirationReason,_this.expirationAtMs,_this.purchasedAtMs,_this.gracePeriodExpirationAtMs);
}

@override
String toString() {
  final _this = this as Event;
  return 'Event(id: ${_this.id}, type: ${_this.type}, eventTimestampMs: ${_this.eventTimestampMs}, appUserId: ${_this.appUserId}, originalAppUserId: ${_this.originalAppUserId}, aliases: ${_this.aliases}, transferredFrom: ${_this.transferredFrom}, transferredTo: ${_this.transferredTo}, productId: ${_this.productId}, entitlementIds: ${_this.entitlementIds}, environment: ${_this.environment}, store: ${_this.store}, periodType: ${_this.periodType}, cancelReason: ${_this.cancelReason}, expirationReason: ${_this.expirationReason}, expirationAtMs: ${_this.expirationAtMs}, purchasedAtMs: ${_this.purchasedAtMs}, gracePeriodExpirationAtMs: ${_this.gracePeriodExpirationAtMs})';
}


}

/// @nodoc
abstract mixin class $EventCopyWith<$Res>  {
  factory $EventCopyWith(Event value, $Res Function(Event) _then) = _$EventCopyWithImpl;
@useResult
$Res call({
 String id, String type,@JsonKey(name: 'event_timestamp_ms') int eventTimestampMs,@JsonKey(includeIfNull: false, name: 'app_user_id') String? appUserId,@JsonKey(includeIfNull: false, name: 'original_app_user_id') String? originalAppUserId,@JsonKey(includeIfNull: false) List<String>? aliases,@JsonKey(includeIfNull: false, name: 'transferred_from') List<String>? transferredFrom,@JsonKey(includeIfNull: false, name: 'transferred_to') List<String>? transferredTo,@JsonKey(includeIfNull: false, name: 'product_id') String? productId,@JsonKey(includeIfNull: false, name: 'entitlement_ids') List<String>? entitlementIds,@JsonKey(includeIfNull: false) Environment? environment,@JsonKey(includeIfNull: false) String? store,@JsonKey(includeIfNull: false, name: 'period_type') String? periodType,@JsonKey(includeIfNull: false, name: 'cancel_reason') String? cancelReason,@JsonKey(includeIfNull: false, name: 'expiration_reason') String? expirationReason,@JsonKey(includeIfNull: false, name: 'expiration_at_ms') int? expirationAtMs,@JsonKey(includeIfNull: false, name: 'purchased_at_ms') int? purchasedAtMs,@JsonKey(includeIfNull: false, name: 'grace_period_expiration_at_ms') int? gracePeriodExpirationAtMs
});




}
/// @nodoc
class _$EventCopyWithImpl<$Res>
    implements $EventCopyWith<$Res> {
  _$EventCopyWithImpl(this._self, this._then);

  final Event _self;
  final $Res Function(Event) _then;

/// Create a copy of Event
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? type = null,Object? eventTimestampMs = null,Object? appUserId = freezed,Object? originalAppUserId = freezed,Object? aliases = freezed,Object? transferredFrom = freezed,Object? transferredTo = freezed,Object? productId = freezed,Object? entitlementIds = freezed,Object? environment = freezed,Object? store = freezed,Object? periodType = freezed,Object? cancelReason = freezed,Object? expirationReason = freezed,Object? expirationAtMs = freezed,Object? purchasedAtMs = freezed,Object? gracePeriodExpirationAtMs = freezed,}) {
  return _then(Event(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as String,eventTimestampMs: null == eventTimestampMs ? _self.eventTimestampMs : eventTimestampMs // ignore: cast_nullable_to_non_nullable
as int,appUserId: freezed == appUserId ? _self.appUserId : appUserId // ignore: cast_nullable_to_non_nullable
as String?,originalAppUserId: freezed == originalAppUserId ? _self.originalAppUserId : originalAppUserId // ignore: cast_nullable_to_non_nullable
as String?,aliases: freezed == aliases ? _self.aliases : aliases // ignore: cast_nullable_to_non_nullable
as List<String>?,transferredFrom: freezed == transferredFrom ? _self.transferredFrom : transferredFrom // ignore: cast_nullable_to_non_nullable
as List<String>?,transferredTo: freezed == transferredTo ? _self.transferredTo : transferredTo // ignore: cast_nullable_to_non_nullable
as List<String>?,productId: freezed == productId ? _self.productId : productId // ignore: cast_nullable_to_non_nullable
as String?,entitlementIds: freezed == entitlementIds ? _self.entitlementIds : entitlementIds // ignore: cast_nullable_to_non_nullable
as List<String>?,environment: freezed == environment ? _self.environment : environment // ignore: cast_nullable_to_non_nullable
as Environment?,store: freezed == store ? _self.store : store // ignore: cast_nullable_to_non_nullable
as String?,periodType: freezed == periodType ? _self.periodType : periodType // ignore: cast_nullable_to_non_nullable
as String?,cancelReason: freezed == cancelReason ? _self.cancelReason : cancelReason // ignore: cast_nullable_to_non_nullable
as String?,expirationReason: freezed == expirationReason ? _self.expirationReason : expirationReason // ignore: cast_nullable_to_non_nullable
as String?,expirationAtMs: freezed == expirationAtMs ? _self.expirationAtMs : expirationAtMs // ignore: cast_nullable_to_non_nullable
as int?,purchasedAtMs: freezed == purchasedAtMs ? _self.purchasedAtMs : purchasedAtMs // ignore: cast_nullable_to_non_nullable
as int?,gracePeriodExpirationAtMs: freezed == gracePeriodExpirationAtMs ? _self.gracePeriodExpirationAtMs : gracePeriodExpirationAtMs // ignore: cast_nullable_to_non_nullable
as int?,
  ));
}

}


/// Adds pattern-matching-related methods to [Event].
extension EventPatterns on Event {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Event value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Event() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Event value)  $default,){
final _that = this;
switch (_that) {
case _Event():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Event value)?  $default,){
final _that = this;
switch (_that) {
case _Event() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String type, @JsonKey(name: 'event_timestamp_ms')  int eventTimestampMs, @JsonKey(includeIfNull: false, name: 'app_user_id')  String? appUserId, @JsonKey(includeIfNull: false, name: 'original_app_user_id')  String? originalAppUserId, @JsonKey(includeIfNull: false)  List<String>? aliases, @JsonKey(includeIfNull: false, name: 'transferred_from')  List<String>? transferredFrom, @JsonKey(includeIfNull: false, name: 'transferred_to')  List<String>? transferredTo, @JsonKey(includeIfNull: false, name: 'product_id')  String? productId, @JsonKey(includeIfNull: false, name: 'entitlement_ids')  List<String>? entitlementIds, @JsonKey(includeIfNull: false)  Environment? environment, @JsonKey(includeIfNull: false)  String? store, @JsonKey(includeIfNull: false, name: 'period_type')  String? periodType, @JsonKey(includeIfNull: false, name: 'cancel_reason')  String? cancelReason, @JsonKey(includeIfNull: false, name: 'expiration_reason')  String? expirationReason, @JsonKey(includeIfNull: false, name: 'expiration_at_ms')  int? expirationAtMs, @JsonKey(includeIfNull: false, name: 'purchased_at_ms')  int? purchasedAtMs, @JsonKey(includeIfNull: false, name: 'grace_period_expiration_at_ms')  int? gracePeriodExpirationAtMs)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Event() when $default != null:
return $default(_that.id,_that.type,_that.eventTimestampMs,_that.appUserId,_that.originalAppUserId,_that.aliases,_that.transferredFrom,_that.transferredTo,_that.productId,_that.entitlementIds,_that.environment,_that.store,_that.periodType,_that.cancelReason,_that.expirationReason,_that.expirationAtMs,_that.purchasedAtMs,_that.gracePeriodExpirationAtMs);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String type, @JsonKey(name: 'event_timestamp_ms')  int eventTimestampMs, @JsonKey(includeIfNull: false, name: 'app_user_id')  String? appUserId, @JsonKey(includeIfNull: false, name: 'original_app_user_id')  String? originalAppUserId, @JsonKey(includeIfNull: false)  List<String>? aliases, @JsonKey(includeIfNull: false, name: 'transferred_from')  List<String>? transferredFrom, @JsonKey(includeIfNull: false, name: 'transferred_to')  List<String>? transferredTo, @JsonKey(includeIfNull: false, name: 'product_id')  String? productId, @JsonKey(includeIfNull: false, name: 'entitlement_ids')  List<String>? entitlementIds, @JsonKey(includeIfNull: false)  Environment? environment, @JsonKey(includeIfNull: false)  String? store, @JsonKey(includeIfNull: false, name: 'period_type')  String? periodType, @JsonKey(includeIfNull: false, name: 'cancel_reason')  String? cancelReason, @JsonKey(includeIfNull: false, name: 'expiration_reason')  String? expirationReason, @JsonKey(includeIfNull: false, name: 'expiration_at_ms')  int? expirationAtMs, @JsonKey(includeIfNull: false, name: 'purchased_at_ms')  int? purchasedAtMs, @JsonKey(includeIfNull: false, name: 'grace_period_expiration_at_ms')  int? gracePeriodExpirationAtMs)  $default,) {final _that = this;
switch (_that) {
case _Event():
return $default(_that.id,_that.type,_that.eventTimestampMs,_that.appUserId,_that.originalAppUserId,_that.aliases,_that.transferredFrom,_that.transferredTo,_that.productId,_that.entitlementIds,_that.environment,_that.store,_that.periodType,_that.cancelReason,_that.expirationReason,_that.expirationAtMs,_that.purchasedAtMs,_that.gracePeriodExpirationAtMs);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String type, @JsonKey(name: 'event_timestamp_ms')  int eventTimestampMs, @JsonKey(includeIfNull: false, name: 'app_user_id')  String? appUserId, @JsonKey(includeIfNull: false, name: 'original_app_user_id')  String? originalAppUserId, @JsonKey(includeIfNull: false)  List<String>? aliases, @JsonKey(includeIfNull: false, name: 'transferred_from')  List<String>? transferredFrom, @JsonKey(includeIfNull: false, name: 'transferred_to')  List<String>? transferredTo, @JsonKey(includeIfNull: false, name: 'product_id')  String? productId, @JsonKey(includeIfNull: false, name: 'entitlement_ids')  List<String>? entitlementIds, @JsonKey(includeIfNull: false)  Environment? environment, @JsonKey(includeIfNull: false)  String? store, @JsonKey(includeIfNull: false, name: 'period_type')  String? periodType, @JsonKey(includeIfNull: false, name: 'cancel_reason')  String? cancelReason, @JsonKey(includeIfNull: false, name: 'expiration_reason')  String? expirationReason, @JsonKey(includeIfNull: false, name: 'expiration_at_ms')  int? expirationAtMs, @JsonKey(includeIfNull: false, name: 'purchased_at_ms')  int? purchasedAtMs, @JsonKey(includeIfNull: false, name: 'grace_period_expiration_at_ms')  int? gracePeriodExpirationAtMs)?  $default,) {final _that = this;
switch (_that) {
case _Event() when $default != null:
return $default(_that.id,_that.type,_that.eventTimestampMs,_that.appUserId,_that.originalAppUserId,_that.aliases,_that.transferredFrom,_that.transferredTo,_that.productId,_that.entitlementIds,_that.environment,_that.store,_that.periodType,_that.cancelReason,_that.expirationReason,_that.expirationAtMs,_that.purchasedAtMs,_that.gracePeriodExpirationAtMs);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _Event implements Event {
  const _Event({required this.id, required this.type, @JsonKey(name: 'event_timestamp_ms') required this.eventTimestampMs, @JsonKey(includeIfNull: false, name: 'app_user_id') this.appUserId, @JsonKey(includeIfNull: false, name: 'original_app_user_id') this.originalAppUserId, @JsonKey(includeIfNull: false)  List<String>? aliases, @JsonKey(includeIfNull: false, name: 'transferred_from')  List<String>? transferredFrom, @JsonKey(includeIfNull: false, name: 'transferred_to')  List<String>? transferredTo, @JsonKey(includeIfNull: false, name: 'product_id') this.productId, @JsonKey(includeIfNull: false, name: 'entitlement_ids')  List<String>? entitlementIds, @JsonKey(includeIfNull: false) this.environment, @JsonKey(includeIfNull: false) this.store, @JsonKey(includeIfNull: false, name: 'period_type') this.periodType, @JsonKey(includeIfNull: false, name: 'cancel_reason') this.cancelReason, @JsonKey(includeIfNull: false, name: 'expiration_reason') this.expirationReason, @JsonKey(includeIfNull: false, name: 'expiration_at_ms') this.expirationAtMs, @JsonKey(includeIfNull: false, name: 'purchased_at_ms') this.purchasedAtMs, @JsonKey(includeIfNull: false, name: 'grace_period_expiration_at_ms') this.gracePeriodExpirationAtMs}): _aliases = aliases,_transferredFrom = transferredFrom,_transferredTo = transferredTo,_entitlementIds = entitlementIds;
  factory _Event.fromJson(Map<String, dynamic> json) => _$EventFromJson(json);

@override final  String id;
@override final  String type;
@override@JsonKey(name: 'event_timestamp_ms') final  int eventTimestampMs;
@override@JsonKey(includeIfNull: false, name: 'app_user_id') final  String? appUserId;
@override@JsonKey(includeIfNull: false, name: 'original_app_user_id') final  String? originalAppUserId;
 final  List<String>? _aliases;
@override@JsonKey(includeIfNull: false) List<String>? get aliases {
  final value = _aliases;
  if (value == null) return null;
  if (_aliases is EqualUnmodifiableListView) return _aliases;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(value);
}

 final  List<String>? _transferredFrom;
@override@JsonKey(includeIfNull: false, name: 'transferred_from') List<String>? get transferredFrom {
  final value = _transferredFrom;
  if (value == null) return null;
  if (_transferredFrom is EqualUnmodifiableListView) return _transferredFrom;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(value);
}

 final  List<String>? _transferredTo;
@override@JsonKey(includeIfNull: false, name: 'transferred_to') List<String>? get transferredTo {
  final value = _transferredTo;
  if (value == null) return null;
  if (_transferredTo is EqualUnmodifiableListView) return _transferredTo;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(value);
}

@override@JsonKey(includeIfNull: false, name: 'product_id') final  String? productId;
 final  List<String>? _entitlementIds;
@override@JsonKey(includeIfNull: false, name: 'entitlement_ids') List<String>? get entitlementIds {
  final value = _entitlementIds;
  if (value == null) return null;
  if (_entitlementIds is EqualUnmodifiableListView) return _entitlementIds;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(value);
}

@override@JsonKey(includeIfNull: false) final  Environment? environment;
@override@JsonKey(includeIfNull: false) final  String? store;
@override@JsonKey(includeIfNull: false, name: 'period_type') final  String? periodType;
@override@JsonKey(includeIfNull: false, name: 'cancel_reason') final  String? cancelReason;
@override@JsonKey(includeIfNull: false, name: 'expiration_reason') final  String? expirationReason;
@override@JsonKey(includeIfNull: false, name: 'expiration_at_ms') final  int? expirationAtMs;
@override@JsonKey(includeIfNull: false, name: 'purchased_at_ms') final  int? purchasedAtMs;
@override@JsonKey(includeIfNull: false, name: 'grace_period_expiration_at_ms') final  int? gracePeriodExpirationAtMs;

/// Create a copy of Event
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$EventCopyWith<_Event> get copyWith => __$EventCopyWithImpl<_Event>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$EventToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _Event&&(identical(other.id, id) || other.id == id)&&(identical(other.type, type) || other.type == type)&&(identical(other.eventTimestampMs, eventTimestampMs) || other.eventTimestampMs == eventTimestampMs)&&(identical(other.appUserId, appUserId) || other.appUserId == appUserId)&&(identical(other.originalAppUserId, originalAppUserId) || other.originalAppUserId == originalAppUserId)&&const DeepCollectionEquality().equals(other.aliases, _aliases)&&const DeepCollectionEquality().equals(other.transferredFrom, _transferredFrom)&&const DeepCollectionEquality().equals(other.transferredTo, _transferredTo)&&(identical(other.productId, productId) || other.productId == productId)&&const DeepCollectionEquality().equals(other.entitlementIds, _entitlementIds)&&(identical(other.environment, environment) || other.environment == environment)&&(identical(other.store, store) || other.store == store)&&(identical(other.periodType, periodType) || other.periodType == periodType)&&(identical(other.cancelReason, cancelReason) || other.cancelReason == cancelReason)&&(identical(other.expirationReason, expirationReason) || other.expirationReason == expirationReason)&&(identical(other.expirationAtMs, expirationAtMs) || other.expirationAtMs == expirationAtMs)&&(identical(other.purchasedAtMs, purchasedAtMs) || other.purchasedAtMs == purchasedAtMs)&&(identical(other.gracePeriodExpirationAtMs, gracePeriodExpirationAtMs) || other.gracePeriodExpirationAtMs == gracePeriodExpirationAtMs));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,id,type,eventTimestampMs,appUserId,originalAppUserId,const DeepCollectionEquality().hash(_aliases),const DeepCollectionEquality().hash(_transferredFrom),const DeepCollectionEquality().hash(_transferredTo),productId,const DeepCollectionEquality().hash(_entitlementIds),environment,store,periodType,cancelReason,expirationReason,expirationAtMs,purchasedAtMs,gracePeriodExpirationAtMs);
}

@override
String toString() {
    return 'Event(id: $id, type: $type, eventTimestampMs: $eventTimestampMs, appUserId: $appUserId, originalAppUserId: $originalAppUserId, aliases: $aliases, transferredFrom: $transferredFrom, transferredTo: $transferredTo, productId: $productId, entitlementIds: $entitlementIds, environment: $environment, store: $store, periodType: $periodType, cancelReason: $cancelReason, expirationReason: $expirationReason, expirationAtMs: $expirationAtMs, purchasedAtMs: $purchasedAtMs, gracePeriodExpirationAtMs: $gracePeriodExpirationAtMs)';
}


}

/// @nodoc
abstract mixin class _$EventCopyWith<$Res> implements $EventCopyWith<$Res> {
  factory _$EventCopyWith(_Event value, $Res Function(_Event) _then) = __$EventCopyWithImpl;
@override @useResult
$Res call({
 String id, String type,@JsonKey(name: 'event_timestamp_ms') int eventTimestampMs,@JsonKey(includeIfNull: false, name: 'app_user_id') String? appUserId,@JsonKey(includeIfNull: false, name: 'original_app_user_id') String? originalAppUserId,@JsonKey(includeIfNull: false) List<String>? aliases,@JsonKey(includeIfNull: false, name: 'transferred_from') List<String>? transferredFrom,@JsonKey(includeIfNull: false, name: 'transferred_to') List<String>? transferredTo,@JsonKey(includeIfNull: false, name: 'product_id') String? productId,@JsonKey(includeIfNull: false, name: 'entitlement_ids') List<String>? entitlementIds,@JsonKey(includeIfNull: false) Environment? environment,@JsonKey(includeIfNull: false) String? store,@JsonKey(includeIfNull: false, name: 'period_type') String? periodType,@JsonKey(includeIfNull: false, name: 'cancel_reason') String? cancelReason,@JsonKey(includeIfNull: false, name: 'expiration_reason') String? expirationReason,@JsonKey(includeIfNull: false, name: 'expiration_at_ms') int? expirationAtMs,@JsonKey(includeIfNull: false, name: 'purchased_at_ms') int? purchasedAtMs,@JsonKey(includeIfNull: false, name: 'grace_period_expiration_at_ms') int? gracePeriodExpirationAtMs
});




}
/// @nodoc
class __$EventCopyWithImpl<$Res>
    implements _$EventCopyWith<$Res> {
  __$EventCopyWithImpl(this._self, this._then);

  final _Event _self;
  final $Res Function(_Event) _then;

/// Create a copy of Event
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? type = null,Object? eventTimestampMs = null,Object? appUserId = freezed,Object? originalAppUserId = freezed,Object? aliases = freezed,Object? transferredFrom = freezed,Object? transferredTo = freezed,Object? productId = freezed,Object? entitlementIds = freezed,Object? environment = freezed,Object? store = freezed,Object? periodType = freezed,Object? cancelReason = freezed,Object? expirationReason = freezed,Object? expirationAtMs = freezed,Object? purchasedAtMs = freezed,Object? gracePeriodExpirationAtMs = freezed,}) {
  return _then(_Event(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,type: null == type ? _self.type : type // ignore: cast_nullable_to_non_nullable
as String,eventTimestampMs: null == eventTimestampMs ? _self.eventTimestampMs : eventTimestampMs // ignore: cast_nullable_to_non_nullable
as int,appUserId: freezed == appUserId ? _self.appUserId : appUserId // ignore: cast_nullable_to_non_nullable
as String?,originalAppUserId: freezed == originalAppUserId ? _self.originalAppUserId : originalAppUserId // ignore: cast_nullable_to_non_nullable
as String?,aliases: freezed == aliases ? _self._aliases : aliases // ignore: cast_nullable_to_non_nullable
as List<String>?,transferredFrom: freezed == transferredFrom ? _self._transferredFrom : transferredFrom // ignore: cast_nullable_to_non_nullable
as List<String>?,transferredTo: freezed == transferredTo ? _self._transferredTo : transferredTo // ignore: cast_nullable_to_non_nullable
as List<String>?,productId: freezed == productId ? _self.productId : productId // ignore: cast_nullable_to_non_nullable
as String?,entitlementIds: freezed == entitlementIds ? _self._entitlementIds : entitlementIds // ignore: cast_nullable_to_non_nullable
as List<String>?,environment: freezed == environment ? _self.environment : environment // ignore: cast_nullable_to_non_nullable
as Environment?,store: freezed == store ? _self.store : store // ignore: cast_nullable_to_non_nullable
as String?,periodType: freezed == periodType ? _self.periodType : periodType // ignore: cast_nullable_to_non_nullable
as String?,cancelReason: freezed == cancelReason ? _self.cancelReason : cancelReason // ignore: cast_nullable_to_non_nullable
as String?,expirationReason: freezed == expirationReason ? _self.expirationReason : expirationReason // ignore: cast_nullable_to_non_nullable
as String?,expirationAtMs: freezed == expirationAtMs ? _self.expirationAtMs : expirationAtMs // ignore: cast_nullable_to_non_nullable
as int?,purchasedAtMs: freezed == purchasedAtMs ? _self.purchasedAtMs : purchasedAtMs // ignore: cast_nullable_to_non_nullable
as int?,gracePeriodExpirationAtMs: freezed == gracePeriodExpirationAtMs ? _self.gracePeriodExpirationAtMs : gracePeriodExpirationAtMs // ignore: cast_nullable_to_non_nullable
as int?,
  ));
}


}

// dart format on
