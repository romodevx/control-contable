// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

part 'ai_quota_state.freezed.dart';
part 'ai_quota_state.g.dart';

@Freezed()
abstract class AiQuotaState with _$AiQuotaState {
  const factory AiQuotaState({
    required int used,
    required int limit,
    @JsonKey(includeIfNull: true, name: 'resets_at')
    required DateTime? resetsAt,
    @JsonKey(name: 'upgrade_required') required bool upgradeRequired,
  }) = _AiQuotaState;

  factory AiQuotaState.fromJson(Map<String, Object?> json) =>
      _$AiQuotaStateFromJson(json);
}
