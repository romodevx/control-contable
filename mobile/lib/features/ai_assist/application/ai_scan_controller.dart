import 'dart:async';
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

/// A localizable failure raised while scanning a document.
enum AiScanFailure {
  /// The selected image or PDF exceeds the device limit.
  photoOrPdfTooLarge,

  /// The selected XML exceeds the device limit.
  xmlTooLarge,

  /// The service did not save the user's consent.
  consentSaveFailed,

  /// The quota request failed.
  quotaUnavailable,

  /// The service could not be reached.
  connectionFailed,

  /// The document could not be read, with advice to recapture it.
  unreadableDocument,

  /// The document is not a supported CFDI.
  unsupportedDocument,

  /// The uploaded document exceeds the service limit.
  uploadedDocumentTooLarge,

  /// The account has used its scan quota.
  quotaExhausted,

  /// The account has used its scan quota and may upgrade.
  quotaExhaustedUpgrade,

  /// The user is rate limited.
  rateLimited,

  /// The service is temporarily unavailable.
  serviceUnavailable,

  /// The same scan was already processed or is still in progress (409).
  alreadyProcessed,

  /// The document failed for an unexpected reason.
  manualCaptureSuggested,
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

  /// Failure code for the latest error.
  AiScanFailure? failure;

  /// Seconds from a numeric Retry-After header, when rate limited.
  int? retryAfterSeconds;
  String? _key;
  File? _file;
  String? _extension;
  String? _taxpayerId;
  bool _disposed = false;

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
    if (_disposed) return;
    if (_file?.path != file.path) await _deletePendingFileBestEffort();
    _file = file;
    _extension = extension.toLowerCase();
    _taxpayerId = taxpayerId;
    _key = _newId();
    result = null;
    failure = null;
    retryAfterSeconds = null;
    if (file.existsSync() && file.lengthSync() > maximumBytes(_extension!)) {
      _fail(
        _extension == 'xml'
            ? AiScanFailure.xmlTooLarge
            : AiScanFailure.photoOrPdfTooLarge,
      );
      await _deletePendingFileBestEffort();
      return;
    }
    await _loadQuota();
    if (status == AiScanStatus.failed) {
      await _deletePendingFileBestEffort();
      return;
    }
    if (_extension != 'xml' && quota?.consent.accepted == false) {
      status = AiScanStatus.needsConsent;
      _notifyListeners();
      return;
    }
    await _upload();
  }

  /// Records the current notice version and resumes the pending upload.
  Future<void> acceptConsentAndContinue() async {
    if (_disposed) return;
    final current = quota;
    if (current == null || !requiresConsent) return;
    try {
      await repository.acceptConsent(current.consent.currentVersion);
      if (_disposed) return;
      await _upload();
    } on Object {
      _fail(AiScanFailure.consentSaveFailed);
      await _deletePendingFileBestEffort();
    }
  }

  /// Cancels the notice without uploading the pending file.
  void cancelConsent() {
    if (_disposed) return;
    if (!requiresConsent) return;
    status = AiScanStatus.idle;
    unawaited(_deletePendingFileBestEffort());
    _notifyListeners();
  }

  /// Retries the latest failed upload with the same idempotency key.
  Future<void> retry() async {
    if (_disposed) return;
    if (status != AiScanStatus.failed || _file == null) return;
    failure = null;
    retryAfterSeconds = null;
    await _upload();
  }

  Future<void> _loadQuota() async {
    if (_disposed) return;
    status = AiScanStatus.loadingQuota;
    _notifyListeners();
    try {
      final loadedQuota = await repository.getQuota();
      if (_disposed) return;
      quota = loadedQuota;
    } on Object {
      if (_disposed) return;
      _fail(AiScanFailure.quotaUnavailable);
    }
  }

  Future<void> _upload() async {
    if (_disposed) return;
    final file = _file;
    final key = _key;
    final taxpayerId = _taxpayerId;
    if (file == null || key == null || taxpayerId == null) return;
    status = AiScanStatus.uploading;
    failure = null;
    retryAfterSeconds = null;
    _notifyListeners();
    try {
      final uploadedDraft = await repository.upload(
        file: file,
        idempotencyKey: key,
        taxpayerId: taxpayerId,
      );
      if (_disposed) return;
      result = uploadedDraft;
      status = AiScanStatus.complete;
      await _deletePendingFileBestEffort();
    } on DioException catch (error) {
      if (_disposed) return;
      final statusCode = error.response?.statusCode;
      final code = _errorCode(error);
      if (statusCode == 409) {
        // The server kept the claim: the first attempt may have been billed.
        // Re-scanning is the user's explicit choice, never automatic.
        _fail(AiScanFailure.alreadyProcessed);
        await _deletePendingFileBestEffort();
        _notifyListeners();
        return;
      }
      if (statusCode == 403 && code == 'consent_required') {
        await _loadQuota();
        if (_disposed) return;
        if (status == AiScanStatus.failed) return;
        status = AiScanStatus.needsConsent;
        _notifyListeners();
        return;
      }
      final mapped = _failure(error);
      _fail(mapped.failure, retryAfterSeconds: mapped.retryAfterSeconds);
    } on SocketException {
      if (_disposed) return;
      _fail(AiScanFailure.connectionFailed);
    } on Object {
      if (_disposed) return;
      _fail(AiScanFailure.manualCaptureSuggested);
    }
    // A failed file is kept so retry() can resend it; the next scan, a
    // cancelled consent or dispose() deletes it.
    _notifyListeners();
  }

  Future<void> _deletePendingFileBestEffort() async {
    final file = _file;
    if (file == null) return;
    _file = null;
    try {
      await file.delete();
    } on Object {
      // Best-effort cleanup (the file may already be gone); never mask state.
    }
  }

  ({AiScanFailure failure, int? retryAfterSeconds}) _failure(
    DioException error,
  ) {
    final statusCode = error.response?.statusCode;
    final code = _errorCode(error);
    if (statusCode == 413) {
      return (
        failure: AiScanFailure.uploadedDocumentTooLarge,
        retryAfterSeconds: null,
      );
    }
    if (statusCode == 400 && code == 'unsupported_file') {
      return (
        failure: AiScanFailure.unsupportedDocument,
        retryAfterSeconds: null,
      );
    }
    if (statusCode == 422 && code == 'not_readable') {
      return (
        failure: AiScanFailure.unreadableDocument,
        retryAfterSeconds: null,
      );
    }
    if (statusCode == 429 && code == 'quota_exhausted') {
      return (
        failure: quota?.upgradeRequired == true
            ? AiScanFailure.quotaExhaustedUpgrade
            : AiScanFailure.quotaExhausted,
        retryAfterSeconds: null,
      );
    }
    if (statusCode == 429 && code == 'rate_limited') {
      final retryAfter = int.tryParse(
        (error.response?.headers.value('Retry-After') ?? '').trim(),
      );
      return (
        failure: AiScanFailure.rateLimited,
        retryAfterSeconds: retryAfter ?? 60,
      );
    }
    if (statusCode == 503) {
      return (
        failure: AiScanFailure.serviceUnavailable,
        retryAfterSeconds: null,
      );
    }
    if (error.type == DioExceptionType.connectionError ||
        error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout) {
      return (failure: AiScanFailure.connectionFailed, retryAfterSeconds: null);
    }
    return (
      failure: AiScanFailure.manualCaptureSuggested,
      retryAfterSeconds: null,
    );
  }

  String? _errorCode(DioException error) {
    final data = error.response?.data;
    if (data is! Map) return null;
    final details = data['error'];
    if (details is Map) return details['code'] as String?;
    return data['code'] as String?;
  }

  void _fail(AiScanFailure failure, {int? retryAfterSeconds}) {
    if (_disposed) return;
    status = AiScanStatus.failed;
    this.failure = failure;
    this.retryAfterSeconds = retryAfterSeconds;
    _notifyListeners();
  }

  void _notifyListeners() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_deletePendingFileBestEffort());
    super.dispose();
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
