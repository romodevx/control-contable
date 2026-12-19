// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

import 'legal_citation_origin.dart';
import 'legal_document_code.dart';

part 'legal_citation.freezed.dart';
part 'legal_citation.g.dart';

@Freezed()
abstract class LegalCitation with _$LegalCitation {
  const factory LegalCitation({
    required String id,
    required LegalDocumentCode document,
    required String reference,
    required String excerpt,
    @JsonKey(name: 'official_url') required String officialUrl,
    @JsonKey(name: 'published_on') required String publishedOn,
    required LegalCitationOrigin origin,
  }) = _LegalCitation;

  factory LegalCitation.fromJson(Map<String, Object?> json) =>
      _$LegalCitationFromJson(json);
}
