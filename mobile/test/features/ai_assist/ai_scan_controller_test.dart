import 'dart:io';

import 'package:control_contable/api/generated/models/access_level.dart';
import 'package:control_contable/api/generated/models/ai_consent_state.dart';
import 'package:control_contable/api/generated/models/ai_quota.dart';
import 'package:control_contable/api/generated/models/ai_quota_counter.dart';
import 'package:control_contable/api/generated/models/ai_quota_state.dart';
import 'package:control_contable/api/generated/models/document_draft.dart';
import 'package:control_contable/api/generated/models/document_draft_direction.dart';
import 'package:control_contable/api/generated/models/document_draft_fields.dart';
import 'package:control_contable/api/generated/models/document_draft_source.dart';
import 'package:control_contable/features/ai_assist/application/ai_scan_controller.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repository implements AiAssistRepository {
  AiQuota quota = const AiQuota(
    scans: AiQuotaCounter(used: 1, limit: 10),
    advice: AiQuotaCounter(used: 0, limit: 10),
    accessLevel: AccessLevel.trial,
    resetsAt: null,
    upgradeRequired: false,
    consent: AiConsentState(currentVersion: 'v1', accepted: false),
  );
  final uploads = <String>[];
  final consents = <String>[];
  final results = <Object>[];

  @override
  Future<AiQuota> getQuota() async => quota;

  @override
  Future<void> acceptConsent(String version) async => consents.add(version);

  @override
  Future<DocumentDraft> upload({
    required File file,
    required String idempotencyKey,
    required String taxpayerId,
  }) async {
    uploads.add(idempotencyKey);
    final next = results.removeAt(0);
    if (next is Exception) throw next;
    return next as DocumentDraft;
  }
}

DocumentDraft _draft() => const DocumentDraft(
  source: DocumentDraftSource.ai,
  direction: DocumentDraftDirection.expense,
  fields: DocumentDraftFields(),
  suggestedCategoryCode: null,
  warnings: [],
  quota: AiQuotaState(
    used: 2,
    limit: 10,
    resetsAt: null,
    upgradeRequired: false,
  ),
);

void main() {
  late _Repository repository;
  late AiScanController controller;
  var id = 0;

  setUp(() {
    id = 0;
    repository = _Repository();
    controller = AiScanController(
      repository: repository,
      newId: () => 'key-${++id}',
    );
  });

  tearDown(() => controller.dispose());

  test(
    'asks consent before image upload and accepts the current version',
    () async {
      final file = File('invoice.jpg');
      repository.results.add(_draft());

      await controller.scan(
        file: file,
        extension: 'jpg',
        taxpayerId: 'taxpayer',
      );

      expect(controller.requiresConsent, isTrue);
      expect(repository.uploads, isEmpty);
      await controller.acceptConsentAndContinue();

      expect(repository.consents, ['v1']);
      expect(repository.uploads, ['key-1']);
      expect(controller.result, isNotNull);
    },
  );

  test('XML bypasses consent and network retries reuse the same key', () async {
    repository.results
      ..add(const SocketException('offline'))
      ..add(_draft())
      ..add(_draft());

    await controller.scan(
      file: File('invoice.xml'),
      extension: 'xml',
      taxpayerId: 'taxpayer',
    );
    await controller.retry();
    await controller.scan(
      file: File('next.xml'),
      extension: 'xml',
      taxpayerId: 'taxpayer',
    );

    expect(repository.consents, isEmpty);
    expect(repository.uploads, ['key-1', 'key-1', 'key-2']);
  });

  test('enforces format-specific limits on device', () {
    expect(AiScanController.maximumBytes('jpg'), 5 * 1024 * 1024);
    expect(AiScanController.maximumBytes('pdf'), 5 * 1024 * 1024);
    expect(AiScanController.maximumBytes('xml'), 1024 * 1024);
  });

  test(
    'rejects files over the device byte limit before the API call',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'ai-assist-size-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final xml = File('${directory.path}/large.xml');
      await xml.writeAsBytes(List<int>.filled(1024 * 1024 + 1, 0));

      await controller.scan(
        file: xml,
        extension: 'xml',
        taxpayerId: 'taxpayer',
      );

      expect(repository.uploads, isEmpty);
      expect(controller.message, 'El archivo XML debe pesar 1 MB o menos');
    },
  );

  test('maps API errors to the fixed Spanish copy', () async {
    final cases = <({int status, String code, String message})>[
      (
        status: 400,
        code: 'unsupported_file',
        message: 'No es un CFDI válido o el archivo no es compatible',
      ),
      (
        status: 413,
        code: 'payload_too_large',
        message: 'El archivo es demasiado grande',
      ),
      (
        status: 422,
        code: 'not_readable',
        message:
            'No pudimos leer el documento; intenta con mejor luz o '
            'captura manual',
      ),
      (
        status: 429,
        code: 'quota_exhausted',
        message: 'Agotaste tus escaneos disponibles.',
      ),
      (
        status: 429,
        code: 'rate_limited',
        message: 'Demasiados intentos, espera 12 segundos',
      ),
      (
        status: 503,
        code: 'upstream_unavailable',
        message: 'El servicio no está disponible; puedes capturar manualmente',
      ),
    ];
    for (final item in cases) {
      repository.results.add(
        DioException(
          requestOptions: RequestOptions(path: '/scan'),
          response: Response<Map<String, Object?>>(
            requestOptions: RequestOptions(path: '/scan'),
            statusCode: item.status,
            data: {
              'error': {'code': item.code},
            },
            headers: Headers.fromMap({
              'retry-after': ['12'],
            }),
          ),
        ),
      );

      await controller.scan(
        file: File('invoice.xml'),
        extension: 'xml',
        taxpayerId: 'taxpayer',
      );

      expect(
        controller.message,
        item.message,
        reason: '${item.status} ${item.code}',
      );
      controller.status = AiScanStatus.idle;
    }
  });
}
