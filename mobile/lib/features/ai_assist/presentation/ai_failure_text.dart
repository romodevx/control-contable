import 'package:control_contable/features/ai_assist/application/ai_advice_controller.dart';
import 'package:control_contable/features/ai_assist/application/ai_error.dart';
import 'package:control_contable/features/ai_assist/application/ai_scan_controller.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// The copy of a failed scan, shared by both looks.
String aiScanFailureText(
  AppLocalizations l10n,
  AiScanFailure failure,
  int? retryAfterSeconds,
) => switch (failure) {
  AiScanFailure.photoOrPdfTooLarge => l10n.aiScanErrorPhotoTooLarge,
  AiScanFailure.xmlTooLarge => l10n.aiScanErrorXmlTooLarge,
  AiScanFailure.consentSaveFailed => l10n.aiScanErrorConsent,
  AiScanFailure.quotaUnavailable => l10n.aiScanErrorQuota,
  AiScanFailure.connectionFailed => l10n.aiScanErrorConnection,
  AiScanFailure.unreadableDocument => l10n.aiScanErrorUnreadable,
  AiScanFailure.unsupportedDocument => l10n.aiScanErrorUnsupported,
  AiScanFailure.alreadyProcessed => l10n.aiScanErrorAlreadyProcessed,
  AiScanFailure.uploadedDocumentTooLarge => l10n.aiScanErrorUploadTooLarge,
  AiScanFailure.quotaExhausted => l10n.aiScanErrorQuotaExhausted,
  AiScanFailure.quotaExhaustedUpgrade => l10n.aiScanErrorQuotaUpgrade,
  AiScanFailure.rateLimited => l10n.aiScanErrorRateLimited(
    retryAfterSeconds ?? 60,
  ),
  AiScanFailure.serviceUnavailable => l10n.aiScanErrorServiceUnavailable,
  AiScanFailure.manualCaptureSuggested => l10n.aiScanErrorManualCapture,
};

/// The copy of [controller]'s failed advice, shared by both looks; a spent
/// quota says how much was used and when it resets (US-AI5).
String aiAdviceFailureText(
  BuildContext context,
  AiAdviceController controller,
) {
  final l10n = AppLocalizations.of(context);
  return switch (controller.failure) {
    AiAdviceFailure.quotaExhausted || AiAdviceFailure.quotaExhaustedUpgrade =>
      _quotaText(context, l10n, controller),
    _ => _otherFailureText(l10n, controller),
  };
}

String _quotaText(
  BuildContext context,
  AppLocalizations l10n,
  AiAdviceController controller,
) {
  final upgrade = controller.failure == AiAdviceFailure.quotaExhaustedUpgrade;
  final quota = controller.quota;
  if (quota == null) {
    return upgrade
        ? l10n.aiAdviceErrorQuotaUpgrade
        : l10n.aiAdviceErrorQuotaExhausted;
  }
  final resetsAt = quota.resetsAt;
  return [
    l10n.aiAdviceQuotaUsed(quota.advice.used, quota.advice.limit),
    if (resetsAt != null)
      l10n.aiAdviceQuotaResets(
        MaterialLocalizations.of(context)
            .formatFullDate(_mexicoCityDay(resetsAt)),
      ),
    if (upgrade)
      l10n.aiAdviceQuotaUpgrade
    else
      l10n.aiAdviceQuotaChooseCategory,
  ].join(' ');
}

/// Mexico City has kept UTC−6 all year since 2022 (no DST).
DateTime _mexicoCityDay(DateTime instant) =>
    instant.toUtc().subtract(const Duration(hours: 6));

String _otherFailureText(
  AppLocalizations l10n,
  AiAdviceController controller,
) => switch (controller.failure) {
  AiAdviceFailure.consentSaveFailed => l10n.aiScanErrorConsent,
  AiAdviceFailure.quotaExhausted => l10n.aiAdviceErrorQuotaExhausted,
  AiAdviceFailure.quotaExhaustedUpgrade => l10n.aiAdviceErrorQuotaUpgrade,
  AiAdviceFailure.rateLimited => l10n.aiScanErrorRateLimited(
    controller.retryAfterSeconds ?? aiDefaultRetryAfterSeconds,
  ),
  AiAdviceFailure.serviceUnavailable => l10n.aiAdviceErrorUnavailable,
  AiAdviceFailure.alreadyProcessed => l10n.aiAdviceErrorAlreadyProcessed,
  AiAdviceFailure.invalidRequest => l10n.aiAdviceErrorInvalid,
  AiAdviceFailure.connectionFailed => l10n.aiScanErrorConnection,
  AiAdviceFailure.unexpected || null => l10n.aiAdviceErrorUnexpected,
};
