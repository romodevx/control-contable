// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

import 'access_level.dart';
import 'ai_consent_state.dart';
import 'ai_quota_counter.dart';

part 'ai_quota.freezed.dart';
part 'ai_quota.g.dart';

@Freezed()
abstract class AiQuota with _$AiQuota {
  const factory AiQuota({
    required AiQuotaCounter scans,
    required AiQuotaCounter advice,

    /// The caller's access level (P0 access policy); `trial` has lifetime limits, `pro`/`comp` monthly limits, `read_only` limit 0.
    @JsonKey(name: 'access_level') required AccessLevel accessLevel,
    @JsonKey(includeIfNull: true, name: 'resets_at')
    required DateTime? resetsAt,
    @JsonKey(name: 'upgrade_required') required bool upgradeRequired,
    required AiConsentState consent,
  }) = _AiQuota;

  factory AiQuota.fromJson(Map<String, Object?> json) =>
      _$AiQuotaFromJson(json);
}
