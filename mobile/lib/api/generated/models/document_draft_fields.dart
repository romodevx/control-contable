// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

import 'draft_cents.dart';
import 'draft_date.dart';
import 'draft_string.dart';

part 'document_draft_fields.freezed.dart';
part 'document_draft_fields.g.dart';

@Freezed()
abstract class DocumentDraftFields with _$DocumentDraftFields {
  const factory DocumentDraftFields({
    @JsonKey(includeIfNull: false, name: 'issued_on') DraftDate? issuedOn,
    @JsonKey(includeIfNull: false, name: 'issuer_rfc') DraftString? issuerRfc,
    @JsonKey(includeIfNull: false, name: 'issuer_name') DraftString? issuerName,
    @JsonKey(includeIfNull: false, name: 'receiver_rfc')
    DraftString? receiverRfc,
    @JsonKey(includeIfNull: false, name: 'receiver_name')
    DraftString? receiverName,
    @JsonKey(includeIfNull: false, name: 'cfdi_uuid') DraftString? cfdiUuid,
    @JsonKey(includeIfNull: false, name: 'payment_method')
    DraftString? paymentMethod,
    @JsonKey(includeIfNull: false, name: 'subtotal_cents')
    DraftCents? subtotalCents,
    @JsonKey(includeIfNull: false, name: 'iva_cents') DraftCents? ivaCents,
    @JsonKey(includeIfNull: false, name: 'isr_withheld_cents')
    DraftCents? isrWithheldCents,
    @JsonKey(includeIfNull: false, name: 'iva_withheld_cents')
    DraftCents? ivaWithheldCents,
    @JsonKey(includeIfNull: false, name: 'total_cents') DraftCents? totalCents,
  }) = _DocumentDraftFields;

  factory DocumentDraftFields.fromJson(Map<String, Object?> json) =>
      _$DocumentDraftFieldsFromJson(json);
}
