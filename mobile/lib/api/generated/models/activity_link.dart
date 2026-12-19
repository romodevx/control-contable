// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

@JsonEnum()
enum ActivityLink {
  @JsonValue('related')
  related('related'),
  @JsonValue('unrelated')
  unrelated('unrelated'),
  @JsonValue('unclear')
  unclear('unclear'),
  @JsonValue('not_evaluated')
  notEvaluated('not_evaluated'),

  /// Default value for all unparsed values, allows backward compatibility when adding new values on the backend.
  $unknown(null);

  const ActivityLink(this.json);

  factory ActivityLink.fromJson(String json) =>
      values.firstWhere((e) => e.json == json, orElse: () => $unknown);

  final String? json;

  @override
  String toString() => json?.toString() ?? super.toString();

  /// Returns all defined enum values excluding the $unknown value.
  static List<ActivityLink> get $valuesDefined =>
      values.where((value) => value != $unknown).toList();
}
