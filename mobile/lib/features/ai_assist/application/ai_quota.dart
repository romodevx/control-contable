import 'package:control_contable/api/generated/models/ai_quota.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The user's AI allowance and access level (`GET /v1/me/ai-quota`), read
/// each time a screen shows it (Ajustes, read-only). Watch it only while
/// `module_aiassist` is on: the endpoint is behind that flag.
final FutureProvider<AiQuota> aiQuotaProvider =
    FutureProvider.autoDispose<AiQuota>(
      (ref) => ref.watch(aiAssistRepositoryProvider).getQuota(),
      name: 'aiQuotaProvider',
    );
