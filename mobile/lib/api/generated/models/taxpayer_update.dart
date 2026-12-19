// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

import 'economic_activity_selection.dart';
import 'rfc_input.dart';

part 'taxpayer_update.freezed.dart';
part 'taxpayer_update.g.dart';

/// Person type is immutable. `rfc` corrects a mistyped RFC of the same person type (OQ-1).
@Freezed()
abstract class TaxpayerUpdate with _$TaxpayerUpdate {
  const factory TaxpayerUpdate({
    /// Trimmed and NFC-normalized; no invisible characters (control, format such as zero-width or bidi controls, line or paragraph separators; a zero-width joiner inside an emoji sequence is allowed): `400 validation_failed`, field code `invisible_characters`.
    @JsonKey(includeIfNull: false, name: 'display_name') String? displayName,
    @JsonKey(includeIfNull: false) RfcInput? rfc,

    /// Set a confirmed SAT activity, or send null to clear it. When `module_activity` is OFF, a write that includes this field returns `400 validation_failed` with field code `module_disabled`; reads omit the field.
    @JsonKey(includeIfNull: false, name: 'economic_activity')
    EconomicActivitySelection? economicActivity,
  }) = _TaxpayerUpdate;

  factory TaxpayerUpdate.fromJson(Map<String, Object?> json) =>
      _$TaxpayerUpdateFromJson(json);
}
