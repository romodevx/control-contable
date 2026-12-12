import 'dart:io';
import 'dart:math';

import 'package:control_contable/api/generated/models/ai_quota.dart';
import 'package:control_contable/api/generated/models/document_draft.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Current phase of one invoice scan attempt.
enum AiScanStatus {
  /// No scan is active.
  idle,

  /// Fetching quota and consent state.
  loadingQuota,

  /// Waiting for the user to accept the AI notice.
  needsConsent,

  /// Sending the document to the API.
  uploading,

  /// A draft is ready for review.
  complete,

  /// The attempt failed but may be retried.
  failed,
}

/// Holds the consent, upload, retry, and result state for one scan action.
class AiScanController extends ChangeNotifier {
  /// Creates a controller with an injectable id factory for deterministic
  /// tests.
  new({required this.repository, String Function()? newId})
    : _newId = newId ?? _uuidV4;

  static const int _photoOrPdfLimit = 5 * 1024 * 1024;
  static const int _xmlLimit = 1024 * 1024;

  /// API used for quota, consent, and document extraction.
  final AiAssistRepository repository;
  final String Function() _newId;

  /// The current attempt state.
  AiScanStatus status = AiScanStatus.idle;

  /// The latest quota returned by the API.
  AiQuota? quota;

  /// Extracted document draft when the attempt succeeds.
  DocumentDraft? result;

  /// Spanish copy describing the latest error.
  String? message;
  String? _key;
  File? _file;
  String? _extension;
  String? _taxpayerId;
  int _conflictRetries = 0;

  /// Whether the current attempt is waiting for consent.
  bool get requiresConsent => status == AiScanStatus.needsConsent;

  /// Maximum local upload size for [extension].
  static int maximumBytes(String extension) =>
      extension.toLowerCase() == 'xml' ? _xmlLimit : _photoOrPdfLimit;

  /// Starts a new scan and allocates a fresh idempotency key.
  Future<void> scan({
    required File file,
    required String extension,
    required String taxpayerId,
  }) async {
    _file = file;
    _extension = extension.toLowerCase();
    _taxpayerId = taxpayerId;
    _key = _newId();
    _conflictRetries = 0;
    result = null;
    message = null;
    if (file.existsSync() && file.lengthSync() > maximumBytes(_extension!)) {
      _fail(
        _extension == 'xml'
            ? 'El archivo XML debe pesar 1 MB o menos'
            : 'El archivo debe pesar 5 MB o menos',
      );
      return;
    }
    await _loadQuota();
    if (status == AiScanStatus.failed) return;
    if (_extension != 'xml' && quota?.consent.accepted == false) {
      status = AiScanStatus.needsConsent;
      notifyListeners();
      return;
    }
    await _upload();
  }

  /// Records the current notice version and resumes the pending upload.
  Future<void> acceptConsentAndContinue() async {
    final current = quota;
    if (current == null || !requiresConsent) return;
    try {
      await repository.acceptConsent(current.consent.currentVersion);
      await _upload();
    } on Object {
      _fail('No pudimos guardar tu consentimiento. Intenta de nuevo.');
    }
  }

  /// Cancels the notice without uploading the pending file.
  void cancelConsent() {
    if (!requiresConsent) return;
    status = AiScanStatus.idle;
    notifyListeners();
  }

  /// Retries the latest failed upload with the same idempotency key.
  Future<void> retry() async {
    if (status != AiScanStatus.failed || _file == null) return;
    message = null;
    await _upload();
  }

  Future<void> _loadQuota() async {
    status = AiScanStatus.loadingQuota;
    notifyListeners();
    try {
      quota = await repository.getQuota();
    } on Object {
      _fail('No pudimos consultar tus escaneos disponibles. Intenta de nuevo.');
    }
  }

  Future<void> _upload() async {
    final file = _file;
    final key = _key;
    final taxpayerId = _taxpayerId;
    if (file == null || key == null || taxpayerId == null) return;
    status = AiScanStatus.uploading;
    message = null;
    notifyListeners();
    try {
      result = await repository.upload(
        file: file,
        idempotencyKey: key,
        taxpayerId: taxpayerId,
      );
      status = AiScanStatus.complete;
    } on DioException catch (error) {
      final statusCode = error.response?.statusCode;
      final code = _errorCode(error);
      if (statusCode == 409 && _conflictRetries == 0) {
        _conflictRetries++;
        _key = _newId();
        await _upload();
        return;
      }
      if (statusCode == 403 && code == 'consent_required') {
        await _loadQuota();
        if (status == AiScanStatus.failed) return;
        status = AiScanStatus.needsConsent;
        notifyListeners();
        return;
      }
      _fail(_errorMessage(error));
    } on SocketException {
      _fail('No pudimos conectar. Revisa tu conexión y reintenta.');
    } on Object {
      _fail(
        'No pudimos leer el documento; intenta de nuevo o captura manualmente.',
      );
    }
    notifyListeners();
  }

  String _errorMessage(DioException error) {
    final statusCode = error.response?.statusCode;
    final code = _errorCode(error);
    if (statusCode == 413) return 'El archivo es demasiado grande';
    if (statusCode == 400 && code == 'unsupported_file') {
      return 'No es un CFDI válido o el archivo no es compatible';
    }
    if (statusCode == 422 && code == 'not_readable') {
      return 'No pudimos leer el documento; intenta con mejor luz o '
          'captura manual';
    }
    if (statusCode == 429 && code == 'quota_exhausted') {
      return quota?.upgradeRequired == true
          ? 'Agotaste tus escaneos disponibles. Mejora tu plan.'
          : 'Agotaste tus escaneos disponibles.';
    }
    if (statusCode == 429 && code == 'rate_limited') {
      final retryAfter = error.response?.headers.value('Retry-After') ?? '60';
      return 'Demasiados intentos, espera $retryAfter segundos';
    }
    if (statusCode == 503) {
      return 'El servicio no está disponible; puedes capturar manualmente';
    }
    if (error.type == DioExceptionType.connectionError ||
        error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout) {
      return 'No pudimos conectar. Revisa tu conexión y reintenta.';
    }
    return 'No pudimos leer el documento; puedes capturarlo manualmente.';
  }

  String? _errorCode(DioException error) {
    final data = error.response?.data;
    if (data is! Map) return null;
    final details = data['error'];
    if (details is Map) return details['code'] as String?;
    return data['code'] as String?;
  }

  void _fail(String text) {
    status = AiScanStatus.failed;
    message = text;
    notifyListeners();
  }

  static String _uuidV4() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }
}
