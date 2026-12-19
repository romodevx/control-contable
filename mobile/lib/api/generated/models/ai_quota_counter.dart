// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:freezed_annotation/freezed_annotation.dart';

part 'ai_quota_counter.freezed.dart';
part 'ai_quota_counter.g.dart';

@Freezed()
abstract class AiQuotaCounter with _$AiQuotaCounter {
  const factory AiQuotaCounter({required int used, required int limit}) =
      _AiQuotaCounter;

  factory AiQuotaCounter.fromJson(Map<String, Object?> json) =>
      _$AiQuotaCounterFromJson(json);
}
