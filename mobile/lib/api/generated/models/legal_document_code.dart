// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

@JsonEnum()
enum LegalDocumentCode {
  @JsonValue('LISR')
  lisr('LISR'),
  @JsonValue('LIVA')
  liva('LIVA'),
  @JsonValue('CFF')
  cff('CFF'),
  @JsonValue('RLISR')
  rlisr('RLISR'),
  @JsonValue('RLIVA')
  rliva('RLIVA'),
  @JsonValue('RCFF')
  rcff('RCFF'),
  @JsonValue('RMF')
  rmf('RMF'),
  @JsonValue('RMF_ANEXO_3')
  rmfAnexo3('RMF_ANEXO_3'),
  @JsonValue('RMF_ANEXO_7')
  rmfAnexo7('RMF_ANEXO_7'),

  /// Default value for all unparsed values, allows backward compatibility when adding new values on the backend.
  $unknown(null);

  const LegalDocumentCode(this.json);

  factory LegalDocumentCode.fromJson(String json) =>
      values.firstWhere((e) => e.json == json, orElse: () => $unknown);

  final String? json;

  @override
  String toString() => json?.toString() ?? super.toString();

  /// Returns all defined enum values excluding the $unknown value.
  static List<LegalDocumentCode> get $valuesDefined =>
      values.where((value) => value != $unknown).toList();
}
