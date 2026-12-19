import 'dart:async';
import 'dart:io';

import 'package:control_contable/api/generated/models/access_level.dart';
import 'package:control_contable/api/generated/models/ai_consent_state.dart';
import 'package:control_contable/api/generated/models/ai_quota.dart';
import 'package:control_contable/api/generated/models/ai_quota_counter.dart';
import 'package:control_contable/api/generated/models/ai_quota_state.dart';
import 'package:control_contable/api/generated/models/deductibility_advice.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_request.dart';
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
  Completer<DocumentDraft>? uploadCompleter;

  @override
  Future<AiQuota> getQuota() async => quota;

  @override
  Future<void> acceptConsent(String version) async => consents.add(version);

  @override
  Future<DocumentDraft> upload({
    required File file,
    required String idempotencyKey,
    required String taxpayerId,
  }) {
    uploads.add(idempotencyKey);
    if (uploadCompleter case final completer?) return completer.future;
    final next = results.removeAt(0);
    if (next is Exception) throw next;
    return Future.value(next as DocumentDraft);
  }

  @override
  Future<DeductibilityAdvice> advise({
    required String taxpayerId,
    required String idempotencyKey,
    required DeductibilityAdviceRequest request,
  }) => throw UnimplementedError();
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
  var controllerDisposed = false;

  setUp(() {
    id = 0;
    controllerDisposed = false;
    repository = _Repository();
    controller = AiScanController(
      repository: repository,
      newId: () => 'key-${++id}',
    );
  });

  tearDown(() {
    if (!controllerDisposed) controller.dispose();
  });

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

  test('deletes a picked temporary file after a successful upload', () async {
    final directory = await Directory.systemTemp.createTemp('ai-scan-success-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/invoice.xml');
    await file.writeAsString('<invoice/>');
    repository.quota = AiQuota(
      scans: repository.quota.scans,
      advice: repository.quota.advice,
      accessLevel: repository.quota.accessLevel,
      resetsAt: repository.quota.resetsAt,
      upgradeRequired: repository.quota.upgradeRequired,
      consent: const AiConsentState(currentVersion: 'v1', accepted: true),
    );
    repository.results.add(_draft());

    await controller.scan(file: file, extension: 'xml', taxpayerId: 'taxpayer');

    expect(file.existsSync(), isFalse);
  });

  test(
    'keeps the picked file after a retryable error so retry can resend it',
    () async {
      final directory = await Directory.systemTemp.createTemp('ai-scan-error-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/invoice.xml')
        ..writeAsStringSync('<invoice/>');
      repository.results
        ..add(const SocketException('offline'))
        ..add(_draft());

      await controller.scan(
        file: file,
        extension: 'xml',
        taxpayerId: 'taxpayer',
      );

      expect(controller.failure, AiScanFailure.connectionFailed);
      expect(file.existsSync(), isTrue);

      await controller.retry();

      expect(repository.uploads, ['key-1', 'key-1']);
      expect(controller.result, isNotNull);
      expect(file.existsSync(), isFalse);
    },
  );

  test('a new scan deletes the previous failed file', () async {
    final directory = await Directory.systemTemp.createTemp('ai-scan-next-');
    addTearDown(() => directory.delete(recursive: true));
    final first = File('${directory.path}/first.xml')
      ..writeAsStringSync('<a/>');
    final second = File('${directory.path}/second.xml')
      ..writeAsStringSync('<b/>');
    repository.results
      ..add(const SocketException('offline'))
      ..add(_draft());

    await controller.scan(file: first, extension: 'xml', taxpayerId: 't');
    await controller.scan(file: second, extension: 'xml', taxpayerId: 't');

    expect(first.existsSync(), isFalse);
    expect(second.existsSync(), isFalse);
  });

  test(
    '409 reports an already processed document without a second upload',
    () async {
      repository.results.add(
        DioException(
          requestOptions: RequestOptions(path: '/scan'),
          response: Response<Map<String, Object?>>(
            requestOptions: RequestOptions(path: '/scan'),
            statusCode: 409,
            data: {
              'error': {'code': 'idempotency_conflict'},
            },
          ),
        ),
      );

      await controller.scan(
        file: File('invoice.xml'),
        extension: 'xml',
        taxpayerId: 'taxpayer',
      );

      expect(repository.uploads, ['key-1']);
      expect(controller.failure, AiScanFailure.alreadyProcessed);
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

  test('upload completion after dispose is ignored', () async {
    repository.quota = repository.quota.copyWith(
      consent: repository.quota.consent.copyWith(accepted: true),
    );
    final upload = Completer<DocumentDraft>();
    repository.uploadCompleter = upload;

    final scan = controller.scan(
      file: File('invoice.xml'),
      extension: 'xml',
      taxpayerId: 'taxpayer',
    );
    await Future<void>.delayed(Duration.zero);
    controller.dispose();
    controllerDisposed = true;
    upload.complete(_draft());

    await expectLater(scan, completes);
    expect(controller.result, isNull);
  });

  test('non-integer Retry-After falls back to sixty seconds', () async {
    repository.results.add(
      DioException(
        requestOptions: RequestOptions(path: '/scan'),
        response: Response<dynamic>(
          requestOptions: RequestOptions(path: '/scan'),
          statusCode: 429,
          headers: Headers.fromMap({
            'retry-after': ['Wed, 21 Oct 2030 07:28:00 GMT'],
          }),
          data: {'code': 'rate_limited'},
        ),
      ),
    );

    await controller.scan(
      file: File('invoice.xml'),
      extension: 'xml',
      taxpayerId: 'taxpayer',
    );

    expect(controller.failure, AiScanFailure.rateLimited);
    expect(controller.retryAfterSeconds, 60);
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
      expect(controller.failure, AiScanFailure.xmlTooLarge);
    },
  );

  test('maps API errors to localizable failure codes', () async {
    final cases = <({int status, String code, AiScanFailure failure})>[
      (
        status: 400,
        code: 'unsupported_file',
        failure: AiScanFailure.unsupportedDocument,
      ),
      (
        status: 413,
        code: 'payload_too_large',
        failure: AiScanFailure.uploadedDocumentTooLarge,
      ),
      (
        status: 422,
        code: 'not_readable',
        failure: AiScanFailure.unreadableDocument,
      ),
      (
        status: 429,
        code: 'quota_exhausted',
        failure: AiScanFailure.quotaExhausted,
      ),
      (status: 429, code: 'rate_limited', failure: AiScanFailure.rateLimited),
      (
        status: 503,
        code: 'upstream_unavailable',
        failure: AiScanFailure.serviceUnavailable,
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
        controller.failure,
        item.failure,
        reason: '${item.status} ${item.code}',
      );
      if (item.failure == AiScanFailure.rateLimited) {
        expect(controller.retryAfterSeconds, 12);
      }
      controller.status = AiScanStatus.idle;
    }
  });
}
