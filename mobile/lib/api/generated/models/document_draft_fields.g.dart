// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'document_draft_fields.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_DocumentDraftFields _$DocumentDraftFieldsFromJson(
  Map<String, dynamic> json,
) => _DocumentDraftFields(
  issuedOn: json['issued_on'] == null
      ? null
      : DraftDate.fromJson(json['issued_on'] as Map<String, dynamic>),
  issuerRfc: json['issuer_rfc'] == null
      ? null
      : DraftString.fromJson(json['issuer_rfc'] as Map<String, dynamic>),
  issuerName: json['issuer_name'] == null
      ? null
      : DraftString.fromJson(json['issuer_name'] as Map<String, dynamic>),
  receiverRfc: json['receiver_rfc'] == null
      ? null
      : DraftString.fromJson(json['receiver_rfc'] as Map<String, dynamic>),
  receiverName: json['receiver_name'] == null
      ? null
      : DraftString.fromJson(json['receiver_name'] as Map<String, dynamic>),
  cfdiUuid: json['cfdi_uuid'] == null
      ? null
      : DraftString.fromJson(json['cfdi_uuid'] as Map<String, dynamic>),
  paymentMethod: json['payment_method'] == null
      ? null
      : DraftString.fromJson(json['payment_method'] as Map<String, dynamic>),
  subtotalCents: json['subtotal_cents'] == null
      ? null
      : DraftCents.fromJson(json['subtotal_cents'] as Map<String, dynamic>),
  ivaCents: json['iva_cents'] == null
      ? null
      : DraftCents.fromJson(json['iva_cents'] as Map<String, dynamic>),
  isrWithheldCents: json['isr_withheld_cents'] == null
      ? null
      : DraftCents.fromJson(json['isr_withheld_cents'] as Map<String, dynamic>),
  ivaWithheldCents: json['iva_withheld_cents'] == null
      ? null
      : DraftCents.fromJson(json['iva_withheld_cents'] as Map<String, dynamic>),
  totalCents: json['total_cents'] == null
      ? null
      : DraftCents.fromJson(json['total_cents'] as Map<String, dynamic>),
);

Map<String, dynamic> _$DocumentDraftFieldsToJson(
  _DocumentDraftFields instance,
) => <String, dynamic>{
  'issued_on': ?instance.issuedOn,
  'issuer_rfc': ?instance.issuerRfc,
  'issuer_name': ?instance.issuerName,
  'receiver_rfc': ?instance.receiverRfc,
  'receiver_name': ?instance.receiverName,
  'cfdi_uuid': ?instance.cfdiUuid,
  'payment_method': ?instance.paymentMethod,
  'subtotal_cents': ?instance.subtotalCents,
  'iva_cents': ?instance.ivaCents,
  'isr_withheld_cents': ?instance.isrWithheldCents,
  'iva_withheld_cents': ?instance.ivaWithheldCents,
  'total_cents': ?instance.totalCents,
};
