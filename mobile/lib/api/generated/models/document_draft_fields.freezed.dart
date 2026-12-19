// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'document_draft_fields.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$DocumentDraftFields {

@JsonKey(includeIfNull: false, name: 'issued_on') DraftDate? get issuedOn;@JsonKey(includeIfNull: false, name: 'issuer_rfc') DraftString? get issuerRfc;@JsonKey(includeIfNull: false, name: 'issuer_name') DraftString? get issuerName;@JsonKey(includeIfNull: false, name: 'receiver_rfc') DraftString? get receiverRfc;@JsonKey(includeIfNull: false, name: 'receiver_name') DraftString? get receiverName;@JsonKey(includeIfNull: false, name: 'cfdi_uuid') DraftString? get cfdiUuid;@JsonKey(includeIfNull: false, name: 'payment_method') DraftString? get paymentMethod;@JsonKey(includeIfNull: false, name: 'subtotal_cents') DraftCents? get subtotalCents;@JsonKey(includeIfNull: false, name: 'iva_cents') DraftCents? get ivaCents;@JsonKey(includeIfNull: false, name: 'isr_withheld_cents') DraftCents? get isrWithheldCents;@JsonKey(includeIfNull: false, name: 'iva_withheld_cents') DraftCents? get ivaWithheldCents;@JsonKey(includeIfNull: false, name: 'total_cents') DraftCents? get totalCents;
/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$DocumentDraftFieldsCopyWith<DocumentDraftFields> get copyWith => _$DocumentDraftFieldsCopyWithImpl<DocumentDraftFields>(this as DocumentDraftFields, _$identity);

  /// Serializes this DocumentDraftFields to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as DocumentDraftFields;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is DocumentDraftFields&&(identical(other.issuedOn, _this.issuedOn) || other.issuedOn == _this.issuedOn)&&(identical(other.issuerRfc, _this.issuerRfc) || other.issuerRfc == _this.issuerRfc)&&(identical(other.issuerName, _this.issuerName) || other.issuerName == _this.issuerName)&&(identical(other.receiverRfc, _this.receiverRfc) || other.receiverRfc == _this.receiverRfc)&&(identical(other.receiverName, _this.receiverName) || other.receiverName == _this.receiverName)&&(identical(other.cfdiUuid, _this.cfdiUuid) || other.cfdiUuid == _this.cfdiUuid)&&(identical(other.paymentMethod, _this.paymentMethod) || other.paymentMethod == _this.paymentMethod)&&(identical(other.subtotalCents, _this.subtotalCents) || other.subtotalCents == _this.subtotalCents)&&(identical(other.ivaCents, _this.ivaCents) || other.ivaCents == _this.ivaCents)&&(identical(other.isrWithheldCents, _this.isrWithheldCents) || other.isrWithheldCents == _this.isrWithheldCents)&&(identical(other.ivaWithheldCents, _this.ivaWithheldCents) || other.ivaWithheldCents == _this.ivaWithheldCents)&&(identical(other.totalCents, _this.totalCents) || other.totalCents == _this.totalCents));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as DocumentDraftFields;
  return Object.hash(runtimeType,_this.issuedOn,_this.issuerRfc,_this.issuerName,_this.receiverRfc,_this.receiverName,_this.cfdiUuid,_this.paymentMethod,_this.subtotalCents,_this.ivaCents,_this.isrWithheldCents,_this.ivaWithheldCents,_this.totalCents);
}

@override
String toString() {
  final _this = this as DocumentDraftFields;
  return 'DocumentDraftFields(issuedOn: ${_this.issuedOn}, issuerRfc: ${_this.issuerRfc}, issuerName: ${_this.issuerName}, receiverRfc: ${_this.receiverRfc}, receiverName: ${_this.receiverName}, cfdiUuid: ${_this.cfdiUuid}, paymentMethod: ${_this.paymentMethod}, subtotalCents: ${_this.subtotalCents}, ivaCents: ${_this.ivaCents}, isrWithheldCents: ${_this.isrWithheldCents}, ivaWithheldCents: ${_this.ivaWithheldCents}, totalCents: ${_this.totalCents})';
}


}

/// @nodoc
abstract mixin class $DocumentDraftFieldsCopyWith<$Res>  {
  factory $DocumentDraftFieldsCopyWith(DocumentDraftFields value, $Res Function(DocumentDraftFields) _then) = _$DocumentDraftFieldsCopyWithImpl;
@useResult
$Res call({
@JsonKey(includeIfNull: false, name: 'issued_on') DraftDate? issuedOn,@JsonKey(includeIfNull: false, name: 'issuer_rfc') DraftString? issuerRfc,@JsonKey(includeIfNull: false, name: 'issuer_name') DraftString? issuerName,@JsonKey(includeIfNull: false, name: 'receiver_rfc') DraftString? receiverRfc,@JsonKey(includeIfNull: false, name: 'receiver_name') DraftString? receiverName,@JsonKey(includeIfNull: false, name: 'cfdi_uuid') DraftString? cfdiUuid,@JsonKey(includeIfNull: false, name: 'payment_method') DraftString? paymentMethod,@JsonKey(includeIfNull: false, name: 'subtotal_cents') DraftCents? subtotalCents,@JsonKey(includeIfNull: false, name: 'iva_cents') DraftCents? ivaCents,@JsonKey(includeIfNull: false, name: 'isr_withheld_cents') DraftCents? isrWithheldCents,@JsonKey(includeIfNull: false, name: 'iva_withheld_cents') DraftCents? ivaWithheldCents,@JsonKey(includeIfNull: false, name: 'total_cents') DraftCents? totalCents
});


$DraftDateCopyWith<$Res>? get issuedOn;$DraftStringCopyWith<$Res>? get issuerRfc;$DraftStringCopyWith<$Res>? get issuerName;$DraftStringCopyWith<$Res>? get receiverRfc;$DraftStringCopyWith<$Res>? get receiverName;$DraftStringCopyWith<$Res>? get cfdiUuid;$DraftStringCopyWith<$Res>? get paymentMethod;$DraftCentsCopyWith<$Res>? get subtotalCents;$DraftCentsCopyWith<$Res>? get ivaCents;$DraftCentsCopyWith<$Res>? get isrWithheldCents;$DraftCentsCopyWith<$Res>? get ivaWithheldCents;$DraftCentsCopyWith<$Res>? get totalCents;

}
/// @nodoc
class _$DocumentDraftFieldsCopyWithImpl<$Res>
    implements $DocumentDraftFieldsCopyWith<$Res> {
  _$DocumentDraftFieldsCopyWithImpl(this._self, this._then);

  final DocumentDraftFields _self;
  final $Res Function(DocumentDraftFields) _then;

/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? issuedOn = freezed,Object? issuerRfc = freezed,Object? issuerName = freezed,Object? receiverRfc = freezed,Object? receiverName = freezed,Object? cfdiUuid = freezed,Object? paymentMethod = freezed,Object? subtotalCents = freezed,Object? ivaCents = freezed,Object? isrWithheldCents = freezed,Object? ivaWithheldCents = freezed,Object? totalCents = freezed,}) {
  return _then(DocumentDraftFields(
issuedOn: freezed == issuedOn ? _self.issuedOn : issuedOn // ignore: cast_nullable_to_non_nullable
as DraftDate?,issuerRfc: freezed == issuerRfc ? _self.issuerRfc : issuerRfc // ignore: cast_nullable_to_non_nullable
as DraftString?,issuerName: freezed == issuerName ? _self.issuerName : issuerName // ignore: cast_nullable_to_non_nullable
as DraftString?,receiverRfc: freezed == receiverRfc ? _self.receiverRfc : receiverRfc // ignore: cast_nullable_to_non_nullable
as DraftString?,receiverName: freezed == receiverName ? _self.receiverName : receiverName // ignore: cast_nullable_to_non_nullable
as DraftString?,cfdiUuid: freezed == cfdiUuid ? _self.cfdiUuid : cfdiUuid // ignore: cast_nullable_to_non_nullable
as DraftString?,paymentMethod: freezed == paymentMethod ? _self.paymentMethod : paymentMethod // ignore: cast_nullable_to_non_nullable
as DraftString?,subtotalCents: freezed == subtotalCents ? _self.subtotalCents : subtotalCents // ignore: cast_nullable_to_non_nullable
as DraftCents?,ivaCents: freezed == ivaCents ? _self.ivaCents : ivaCents // ignore: cast_nullable_to_non_nullable
as DraftCents?,isrWithheldCents: freezed == isrWithheldCents ? _self.isrWithheldCents : isrWithheldCents // ignore: cast_nullable_to_non_nullable
as DraftCents?,ivaWithheldCents: freezed == ivaWithheldCents ? _self.ivaWithheldCents : ivaWithheldCents // ignore: cast_nullable_to_non_nullable
as DraftCents?,totalCents: freezed == totalCents ? _self.totalCents : totalCents // ignore: cast_nullable_to_non_nullable
as DraftCents?,
  ));
}
/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftDateCopyWith<$Res>? get issuedOn {
    if (_self.issuedOn == null) {
    return null;
  }

  return $DraftDateCopyWith<$Res>(_self.issuedOn!, (value) {
    return _then(_self.copyWith(issuedOn: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftStringCopyWith<$Res>? get issuerRfc {
    if (_self.issuerRfc == null) {
    return null;
  }

  return $DraftStringCopyWith<$Res>(_self.issuerRfc!, (value) {
    return _then(_self.copyWith(issuerRfc: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftStringCopyWith<$Res>? get issuerName {
    if (_self.issuerName == null) {
    return null;
  }

  return $DraftStringCopyWith<$Res>(_self.issuerName!, (value) {
    return _then(_self.copyWith(issuerName: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftStringCopyWith<$Res>? get receiverRfc {
    if (_self.receiverRfc == null) {
    return null;
  }

  return $DraftStringCopyWith<$Res>(_self.receiverRfc!, (value) {
    return _then(_self.copyWith(receiverRfc: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftStringCopyWith<$Res>? get receiverName {
    if (_self.receiverName == null) {
    return null;
  }

  return $DraftStringCopyWith<$Res>(_self.receiverName!, (value) {
    return _then(_self.copyWith(receiverName: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftStringCopyWith<$Res>? get cfdiUuid {
    if (_self.cfdiUuid == null) {
    return null;
  }

  return $DraftStringCopyWith<$Res>(_self.cfdiUuid!, (value) {
    return _then(_self.copyWith(cfdiUuid: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftStringCopyWith<$Res>? get paymentMethod {
    if (_self.paymentMethod == null) {
    return null;
  }

  return $DraftStringCopyWith<$Res>(_self.paymentMethod!, (value) {
    return _then(_self.copyWith(paymentMethod: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftCentsCopyWith<$Res>? get subtotalCents {
    if (_self.subtotalCents == null) {
    return null;
  }

  return $DraftCentsCopyWith<$Res>(_self.subtotalCents!, (value) {
    return _then(_self.copyWith(subtotalCents: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftCentsCopyWith<$Res>? get ivaCents {
    if (_self.ivaCents == null) {
    return null;
  }

  return $DraftCentsCopyWith<$Res>(_self.ivaCents!, (value) {
    return _then(_self.copyWith(ivaCents: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftCentsCopyWith<$Res>? get isrWithheldCents {
    if (_self.isrWithheldCents == null) {
    return null;
  }

  return $DraftCentsCopyWith<$Res>(_self.isrWithheldCents!, (value) {
    return _then(_self.copyWith(isrWithheldCents: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftCentsCopyWith<$Res>? get ivaWithheldCents {
    if (_self.ivaWithheldCents == null) {
    return null;
  }

  return $DraftCentsCopyWith<$Res>(_self.ivaWithheldCents!, (value) {
    return _then(_self.copyWith(ivaWithheldCents: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftCentsCopyWith<$Res>? get totalCents {
    if (_self.totalCents == null) {
    return null;
  }

  return $DraftCentsCopyWith<$Res>(_self.totalCents!, (value) {
    return _then(_self.copyWith(totalCents: value));
  });
}
}


/// Adds pattern-matching-related methods to [DocumentDraftFields].
extension DocumentDraftFieldsPatterns on DocumentDraftFields {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _DocumentDraftFields value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _DocumentDraftFields() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _DocumentDraftFields value)  $default,){
final _that = this;
switch (_that) {
case _DocumentDraftFields():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _DocumentDraftFields value)?  $default,){
final _that = this;
switch (_that) {
case _DocumentDraftFields() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function(@JsonKey(includeIfNull: false, name: 'issued_on')  DraftDate? issuedOn, @JsonKey(includeIfNull: false, name: 'issuer_rfc')  DraftString? issuerRfc, @JsonKey(includeIfNull: false, name: 'issuer_name')  DraftString? issuerName, @JsonKey(includeIfNull: false, name: 'receiver_rfc')  DraftString? receiverRfc, @JsonKey(includeIfNull: false, name: 'receiver_name')  DraftString? receiverName, @JsonKey(includeIfNull: false, name: 'cfdi_uuid')  DraftString? cfdiUuid, @JsonKey(includeIfNull: false, name: 'payment_method')  DraftString? paymentMethod, @JsonKey(includeIfNull: false, name: 'subtotal_cents')  DraftCents? subtotalCents, @JsonKey(includeIfNull: false, name: 'iva_cents')  DraftCents? ivaCents, @JsonKey(includeIfNull: false, name: 'isr_withheld_cents')  DraftCents? isrWithheldCents, @JsonKey(includeIfNull: false, name: 'iva_withheld_cents')  DraftCents? ivaWithheldCents, @JsonKey(includeIfNull: false, name: 'total_cents')  DraftCents? totalCents)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _DocumentDraftFields() when $default != null:
return $default(_that.issuedOn,_that.issuerRfc,_that.issuerName,_that.receiverRfc,_that.receiverName,_that.cfdiUuid,_that.paymentMethod,_that.subtotalCents,_that.ivaCents,_that.isrWithheldCents,_that.ivaWithheldCents,_that.totalCents);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function(@JsonKey(includeIfNull: false, name: 'issued_on')  DraftDate? issuedOn, @JsonKey(includeIfNull: false, name: 'issuer_rfc')  DraftString? issuerRfc, @JsonKey(includeIfNull: false, name: 'issuer_name')  DraftString? issuerName, @JsonKey(includeIfNull: false, name: 'receiver_rfc')  DraftString? receiverRfc, @JsonKey(includeIfNull: false, name: 'receiver_name')  DraftString? receiverName, @JsonKey(includeIfNull: false, name: 'cfdi_uuid')  DraftString? cfdiUuid, @JsonKey(includeIfNull: false, name: 'payment_method')  DraftString? paymentMethod, @JsonKey(includeIfNull: false, name: 'subtotal_cents')  DraftCents? subtotalCents, @JsonKey(includeIfNull: false, name: 'iva_cents')  DraftCents? ivaCents, @JsonKey(includeIfNull: false, name: 'isr_withheld_cents')  DraftCents? isrWithheldCents, @JsonKey(includeIfNull: false, name: 'iva_withheld_cents')  DraftCents? ivaWithheldCents, @JsonKey(includeIfNull: false, name: 'total_cents')  DraftCents? totalCents)  $default,) {final _that = this;
switch (_that) {
case _DocumentDraftFields():
return $default(_that.issuedOn,_that.issuerRfc,_that.issuerName,_that.receiverRfc,_that.receiverName,_that.cfdiUuid,_that.paymentMethod,_that.subtotalCents,_that.ivaCents,_that.isrWithheldCents,_that.ivaWithheldCents,_that.totalCents);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function(@JsonKey(includeIfNull: false, name: 'issued_on')  DraftDate? issuedOn, @JsonKey(includeIfNull: false, name: 'issuer_rfc')  DraftString? issuerRfc, @JsonKey(includeIfNull: false, name: 'issuer_name')  DraftString? issuerName, @JsonKey(includeIfNull: false, name: 'receiver_rfc')  DraftString? receiverRfc, @JsonKey(includeIfNull: false, name: 'receiver_name')  DraftString? receiverName, @JsonKey(includeIfNull: false, name: 'cfdi_uuid')  DraftString? cfdiUuid, @JsonKey(includeIfNull: false, name: 'payment_method')  DraftString? paymentMethod, @JsonKey(includeIfNull: false, name: 'subtotal_cents')  DraftCents? subtotalCents, @JsonKey(includeIfNull: false, name: 'iva_cents')  DraftCents? ivaCents, @JsonKey(includeIfNull: false, name: 'isr_withheld_cents')  DraftCents? isrWithheldCents, @JsonKey(includeIfNull: false, name: 'iva_withheld_cents')  DraftCents? ivaWithheldCents, @JsonKey(includeIfNull: false, name: 'total_cents')  DraftCents? totalCents)?  $default,) {final _that = this;
switch (_that) {
case _DocumentDraftFields() when $default != null:
return $default(_that.issuedOn,_that.issuerRfc,_that.issuerName,_that.receiverRfc,_that.receiverName,_that.cfdiUuid,_that.paymentMethod,_that.subtotalCents,_that.ivaCents,_that.isrWithheldCents,_that.ivaWithheldCents,_that.totalCents);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _DocumentDraftFields implements DocumentDraftFields {
  const _DocumentDraftFields({@JsonKey(includeIfNull: false, name: 'issued_on') this.issuedOn, @JsonKey(includeIfNull: false, name: 'issuer_rfc') this.issuerRfc, @JsonKey(includeIfNull: false, name: 'issuer_name') this.issuerName, @JsonKey(includeIfNull: false, name: 'receiver_rfc') this.receiverRfc, @JsonKey(includeIfNull: false, name: 'receiver_name') this.receiverName, @JsonKey(includeIfNull: false, name: 'cfdi_uuid') this.cfdiUuid, @JsonKey(includeIfNull: false, name: 'payment_method') this.paymentMethod, @JsonKey(includeIfNull: false, name: 'subtotal_cents') this.subtotalCents, @JsonKey(includeIfNull: false, name: 'iva_cents') this.ivaCents, @JsonKey(includeIfNull: false, name: 'isr_withheld_cents') this.isrWithheldCents, @JsonKey(includeIfNull: false, name: 'iva_withheld_cents') this.ivaWithheldCents, @JsonKey(includeIfNull: false, name: 'total_cents') this.totalCents});
  factory _DocumentDraftFields.fromJson(Map<String, dynamic> json) => _$DocumentDraftFieldsFromJson(json);

@override@JsonKey(includeIfNull: false, name: 'issued_on') final  DraftDate? issuedOn;
@override@JsonKey(includeIfNull: false, name: 'issuer_rfc') final  DraftString? issuerRfc;
@override@JsonKey(includeIfNull: false, name: 'issuer_name') final  DraftString? issuerName;
@override@JsonKey(includeIfNull: false, name: 'receiver_rfc') final  DraftString? receiverRfc;
@override@JsonKey(includeIfNull: false, name: 'receiver_name') final  DraftString? receiverName;
@override@JsonKey(includeIfNull: false, name: 'cfdi_uuid') final  DraftString? cfdiUuid;
@override@JsonKey(includeIfNull: false, name: 'payment_method') final  DraftString? paymentMethod;
@override@JsonKey(includeIfNull: false, name: 'subtotal_cents') final  DraftCents? subtotalCents;
@override@JsonKey(includeIfNull: false, name: 'iva_cents') final  DraftCents? ivaCents;
@override@JsonKey(includeIfNull: false, name: 'isr_withheld_cents') final  DraftCents? isrWithheldCents;
@override@JsonKey(includeIfNull: false, name: 'iva_withheld_cents') final  DraftCents? ivaWithheldCents;
@override@JsonKey(includeIfNull: false, name: 'total_cents') final  DraftCents? totalCents;

/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$DocumentDraftFieldsCopyWith<_DocumentDraftFields> get copyWith => __$DocumentDraftFieldsCopyWithImpl<_DocumentDraftFields>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$DocumentDraftFieldsToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _DocumentDraftFields&&(identical(other.issuedOn, issuedOn) || other.issuedOn == issuedOn)&&(identical(other.issuerRfc, issuerRfc) || other.issuerRfc == issuerRfc)&&(identical(other.issuerName, issuerName) || other.issuerName == issuerName)&&(identical(other.receiverRfc, receiverRfc) || other.receiverRfc == receiverRfc)&&(identical(other.receiverName, receiverName) || other.receiverName == receiverName)&&(identical(other.cfdiUuid, cfdiUuid) || other.cfdiUuid == cfdiUuid)&&(identical(other.paymentMethod, paymentMethod) || other.paymentMethod == paymentMethod)&&(identical(other.subtotalCents, subtotalCents) || other.subtotalCents == subtotalCents)&&(identical(other.ivaCents, ivaCents) || other.ivaCents == ivaCents)&&(identical(other.isrWithheldCents, isrWithheldCents) || other.isrWithheldCents == isrWithheldCents)&&(identical(other.ivaWithheldCents, ivaWithheldCents) || other.ivaWithheldCents == ivaWithheldCents)&&(identical(other.totalCents, totalCents) || other.totalCents == totalCents));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,issuedOn,issuerRfc,issuerName,receiverRfc,receiverName,cfdiUuid,paymentMethod,subtotalCents,ivaCents,isrWithheldCents,ivaWithheldCents,totalCents);
}

@override
String toString() {
    return 'DocumentDraftFields(issuedOn: $issuedOn, issuerRfc: $issuerRfc, issuerName: $issuerName, receiverRfc: $receiverRfc, receiverName: $receiverName, cfdiUuid: $cfdiUuid, paymentMethod: $paymentMethod, subtotalCents: $subtotalCents, ivaCents: $ivaCents, isrWithheldCents: $isrWithheldCents, ivaWithheldCents: $ivaWithheldCents, totalCents: $totalCents)';
}


}

/// @nodoc
abstract mixin class _$DocumentDraftFieldsCopyWith<$Res> implements $DocumentDraftFieldsCopyWith<$Res> {
  factory _$DocumentDraftFieldsCopyWith(_DocumentDraftFields value, $Res Function(_DocumentDraftFields) _then) = __$DocumentDraftFieldsCopyWithImpl;
@override @useResult
$Res call({
@JsonKey(includeIfNull: false, name: 'issued_on') DraftDate? issuedOn,@JsonKey(includeIfNull: false, name: 'issuer_rfc') DraftString? issuerRfc,@JsonKey(includeIfNull: false, name: 'issuer_name') DraftString? issuerName,@JsonKey(includeIfNull: false, name: 'receiver_rfc') DraftString? receiverRfc,@JsonKey(includeIfNull: false, name: 'receiver_name') DraftString? receiverName,@JsonKey(includeIfNull: false, name: 'cfdi_uuid') DraftString? cfdiUuid,@JsonKey(includeIfNull: false, name: 'payment_method') DraftString? paymentMethod,@JsonKey(includeIfNull: false, name: 'subtotal_cents') DraftCents? subtotalCents,@JsonKey(includeIfNull: false, name: 'iva_cents') DraftCents? ivaCents,@JsonKey(includeIfNull: false, name: 'isr_withheld_cents') DraftCents? isrWithheldCents,@JsonKey(includeIfNull: false, name: 'iva_withheld_cents') DraftCents? ivaWithheldCents,@JsonKey(includeIfNull: false, name: 'total_cents') DraftCents? totalCents
});


@override $DraftDateCopyWith<$Res>? get issuedOn;@override $DraftStringCopyWith<$Res>? get issuerRfc;@override $DraftStringCopyWith<$Res>? get issuerName;@override $DraftStringCopyWith<$Res>? get receiverRfc;@override $DraftStringCopyWith<$Res>? get receiverName;@override $DraftStringCopyWith<$Res>? get cfdiUuid;@override $DraftStringCopyWith<$Res>? get paymentMethod;@override $DraftCentsCopyWith<$Res>? get subtotalCents;@override $DraftCentsCopyWith<$Res>? get ivaCents;@override $DraftCentsCopyWith<$Res>? get isrWithheldCents;@override $DraftCentsCopyWith<$Res>? get ivaWithheldCents;@override $DraftCentsCopyWith<$Res>? get totalCents;

}
/// @nodoc
class __$DocumentDraftFieldsCopyWithImpl<$Res>
    implements _$DocumentDraftFieldsCopyWith<$Res> {
  __$DocumentDraftFieldsCopyWithImpl(this._self, this._then);

  final _DocumentDraftFields _self;
  final $Res Function(_DocumentDraftFields) _then;

/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? issuedOn = freezed,Object? issuerRfc = freezed,Object? issuerName = freezed,Object? receiverRfc = freezed,Object? receiverName = freezed,Object? cfdiUuid = freezed,Object? paymentMethod = freezed,Object? subtotalCents = freezed,Object? ivaCents = freezed,Object? isrWithheldCents = freezed,Object? ivaWithheldCents = freezed,Object? totalCents = freezed,}) {
  return _then(_DocumentDraftFields(
issuedOn: freezed == issuedOn ? _self.issuedOn : issuedOn // ignore: cast_nullable_to_non_nullable
as DraftDate?,issuerRfc: freezed == issuerRfc ? _self.issuerRfc : issuerRfc // ignore: cast_nullable_to_non_nullable
as DraftString?,issuerName: freezed == issuerName ? _self.issuerName : issuerName // ignore: cast_nullable_to_non_nullable
as DraftString?,receiverRfc: freezed == receiverRfc ? _self.receiverRfc : receiverRfc // ignore: cast_nullable_to_non_nullable
as DraftString?,receiverName: freezed == receiverName ? _self.receiverName : receiverName // ignore: cast_nullable_to_non_nullable
as DraftString?,cfdiUuid: freezed == cfdiUuid ? _self.cfdiUuid : cfdiUuid // ignore: cast_nullable_to_non_nullable
as DraftString?,paymentMethod: freezed == paymentMethod ? _self.paymentMethod : paymentMethod // ignore: cast_nullable_to_non_nullable
as DraftString?,subtotalCents: freezed == subtotalCents ? _self.subtotalCents : subtotalCents // ignore: cast_nullable_to_non_nullable
as DraftCents?,ivaCents: freezed == ivaCents ? _self.ivaCents : ivaCents // ignore: cast_nullable_to_non_nullable
as DraftCents?,isrWithheldCents: freezed == isrWithheldCents ? _self.isrWithheldCents : isrWithheldCents // ignore: cast_nullable_to_non_nullable
as DraftCents?,ivaWithheldCents: freezed == ivaWithheldCents ? _self.ivaWithheldCents : ivaWithheldCents // ignore: cast_nullable_to_non_nullable
as DraftCents?,totalCents: freezed == totalCents ? _self.totalCents : totalCents // ignore: cast_nullable_to_non_nullable
as DraftCents?,
  ));
}

/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftDateCopyWith<$Res>? get issuedOn {
    if (_self.issuedOn == null) {
    return null;
  }

  return $DraftDateCopyWith<$Res>(_self.issuedOn!, (value) {
    return _then(_self.copyWith(issuedOn: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftStringCopyWith<$Res>? get issuerRfc {
    if (_self.issuerRfc == null) {
    return null;
  }

  return $DraftStringCopyWith<$Res>(_self.issuerRfc!, (value) {
    return _then(_self.copyWith(issuerRfc: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftStringCopyWith<$Res>? get issuerName {
    if (_self.issuerName == null) {
    return null;
  }

  return $DraftStringCopyWith<$Res>(_self.issuerName!, (value) {
    return _then(_self.copyWith(issuerName: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftStringCopyWith<$Res>? get receiverRfc {
    if (_self.receiverRfc == null) {
    return null;
  }

  return $DraftStringCopyWith<$Res>(_self.receiverRfc!, (value) {
    return _then(_self.copyWith(receiverRfc: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftStringCopyWith<$Res>? get receiverName {
    if (_self.receiverName == null) {
    return null;
  }

  return $DraftStringCopyWith<$Res>(_self.receiverName!, (value) {
    return _then(_self.copyWith(receiverName: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftStringCopyWith<$Res>? get cfdiUuid {
    if (_self.cfdiUuid == null) {
    return null;
  }

  return $DraftStringCopyWith<$Res>(_self.cfdiUuid!, (value) {
    return _then(_self.copyWith(cfdiUuid: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftStringCopyWith<$Res>? get paymentMethod {
    if (_self.paymentMethod == null) {
    return null;
  }

  return $DraftStringCopyWith<$Res>(_self.paymentMethod!, (value) {
    return _then(_self.copyWith(paymentMethod: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftCentsCopyWith<$Res>? get subtotalCents {
    if (_self.subtotalCents == null) {
    return null;
  }

  return $DraftCentsCopyWith<$Res>(_self.subtotalCents!, (value) {
    return _then(_self.copyWith(subtotalCents: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftCentsCopyWith<$Res>? get ivaCents {
    if (_self.ivaCents == null) {
    return null;
  }

  return $DraftCentsCopyWith<$Res>(_self.ivaCents!, (value) {
    return _then(_self.copyWith(ivaCents: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftCentsCopyWith<$Res>? get isrWithheldCents {
    if (_self.isrWithheldCents == null) {
    return null;
  }

  return $DraftCentsCopyWith<$Res>(_self.isrWithheldCents!, (value) {
    return _then(_self.copyWith(isrWithheldCents: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftCentsCopyWith<$Res>? get ivaWithheldCents {
    if (_self.ivaWithheldCents == null) {
    return null;
  }

  return $DraftCentsCopyWith<$Res>(_self.ivaWithheldCents!, (value) {
    return _then(_self.copyWith(ivaWithheldCents: value));
  });
}/// Create a copy of DocumentDraftFields
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$DraftCentsCopyWith<$Res>? get totalCents {
    if (_self.totalCents == null) {
    return null;
  }

  return $DraftCentsCopyWith<$Res>(_self.totalCents!, (value) {
    return _then(_self.copyWith(totalCents: value));
  });
}
}

// dart format on
