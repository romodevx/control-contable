// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'legal_citation.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_LegalCitation _$LegalCitationFromJson(Map<String, dynamic> json) =>
    _LegalCitation(
      id: json['id'] as String,
      document: LegalDocumentCode.fromJson(json['document'] as String),
      reference: json['reference'] as String,
      excerpt: json['excerpt'] as String,
      officialUrl: json['official_url'] as String,
      publishedOn: json['published_on'] as String,
      origin: LegalCitationOrigin.fromJson(json['origin'] as String),
    );

Map<String, dynamic> _$LegalCitationToJson(_LegalCitation instance) =>
    <String, dynamic>{
      'id': instance.id,
      'document': _$LegalDocumentCodeEnumMap[instance.document]!,
      'reference': instance.reference,
      'excerpt': instance.excerpt,
      'official_url': instance.officialUrl,
      'published_on': instance.publishedOn,
      'origin': _$LegalCitationOriginEnumMap[instance.origin]!,
    };

const _$LegalDocumentCodeEnumMap = {
  LegalDocumentCode.lisr: 'LISR',
  LegalDocumentCode.liva: 'LIVA',
  LegalDocumentCode.cff: 'CFF',
  LegalDocumentCode.rlisr: 'RLISR',
  LegalDocumentCode.rliva: 'RLIVA',
  LegalDocumentCode.rcff: 'RCFF',
  LegalDocumentCode.rmf: 'RMF',
  LegalDocumentCode.rmfAnexo3: 'RMF_ANEXO_3',
  LegalDocumentCode.rmfAnexo7: 'RMF_ANEXO_7',
  LegalDocumentCode.$unknown: r'$unknown',
};

const _$LegalCitationOriginEnumMap = {
  LegalCitationOrigin.rule: 'rule',
  LegalCitationOrigin.retrieved: 'retrieved',
  LegalCitationOrigin.$unknown: r'$unknown',
};
