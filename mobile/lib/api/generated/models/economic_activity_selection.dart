// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

import 'economic_activity_code.dart';

part 'economic_activity_selection.freezed.dart';
part 'economic_activity_selection.g.dart';

@Freezed()
abstract class EconomicActivitySelection with _$EconomicActivitySelection {
  const factory EconomicActivitySelection({
    required EconomicActivityCode code,

    /// Short user-confirmed label; trimmed and NFC-normalized. Control, format (including zero-width or bidi controls), line and paragraph separators answer `400 validation_failed` with field code `invisible_characters`. Raw giro free text is never stored.
    required String label,
  }) = _EconomicActivitySelection;

  factory EconomicActivitySelection.fromJson(Map<String, Object?> json) =>
      _$EconomicActivitySelectionFromJson(json);
}
