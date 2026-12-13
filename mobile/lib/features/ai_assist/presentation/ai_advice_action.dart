import 'dart:async';

import 'package:control_contable/api/generated/models/deductibility_advice.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_request.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_source.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_verdict.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/features/ai_assist/application/ai_advice_controller.dart';
import 'package:control_contable/features/ai_assist/application/ai_error.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_privacy_link.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Flag-gated "¿Es deducible?" entry of the expense form (US-AI4).
///
/// [request] reads the form facts when tapped; `null` means they are
/// incomplete and the sheet says what is missing without calling the API.
class AiAdviceAction extends ConsumerStatefulWidget {
  /// Creates the advice entry for the taxpayer's expense form.
  const new({required this.taxpayerId, required this.request, super.key});

  /// Taxpayer that owns the expense form.
  final String taxpayerId;

  /// Builds the advice request from the current form values.
  final DeductibilityAdviceRequest? Function() request;

  @override
  ConsumerState<AiAdviceAction> createState() => _AiAdviceActionState();
}

class _AiAdviceActionState extends ConsumerState<AiAdviceAction> {
  late final AiAdviceController _controller;

  @override
  void initState() {
    super.initState();
    // Created eagerly: a lazy field would first touch `ref` in dispose().
    _controller = AiAdviceController(
      repository: ref.read(aiAssistRepositoryProvider),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final request = widget.request();
    if (request != null) {
      unawaited(
        _controller.ask(taxpayerId: widget.taxpayerId, request: request),
      );
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => request == null
          ? _Message(AppLocalizations.of(context).aiAdviceMissingFacts)
          : ListenableBuilder(
              listenable: _controller,
              builder: (context, _) => _AdviceSheet(controller: _controller),
            ),
    );
    _controller.cancelConsent();
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.useFlag(AppModule.aiAssist)) return const SizedBox.shrink();
    // Disabled while a question is in flight: a second one would drop the
    // first answer after the server already billed it.
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: _controller.status == AiAdviceStatus.loading
              ? null
              : () => unawaited(_open()),
          icon: const Icon(Icons.help_outline),
          label: Text(AppLocalizations.of(context).aiAdviceAction),
        ),
      ),
    );
  }
}

class _AdviceSheet extends ConsumerWidget {
  const new({required this.controller});

  final AiAdviceController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return switch (controller.status) {
      AiAdviceStatus.needsConsent => _Sheet(
        children: [
          _Title(l10n.aiScanPrivacyTitle),
          Text(l10n.aiAdvicePrivacyBody),
          TextButton(
            onPressed: () => unawaited(openAiPrivacyNotice(context, ref)),
            child: Text(l10n.aiScanReadPrivacy),
          ),
          FilledButton(
            onPressed: () => unawaited(controller.acceptConsentAndContinue()),
            child: Text(l10n.aiScanAccept),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.aiScanCancel),
          ),
        ],
      ),
      AiAdviceStatus.complete when controller.result != null => _Result(
        advice: controller.result!,
      ),
      AiAdviceStatus.failed => _Sheet(
        children: [
          _Title(l10n.aiAdviceAction),
          Semantics(
            liveRegion: true,
            child: Text(
              _failureText(context, l10n),
              key: const Key('ai-advice-failure'),
            ),
          ),
          const SizedBox(height: 12),
          if (controller.canRetry)
            FilledButton(
              onPressed: () => unawaited(controller.retry()),
              child: Text(l10n.aiScanRetry),
            ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.aiAdviceClose),
          ),
        ],
      ),
      _ => _Sheet(
        children: [
          _Title(l10n.aiAdviceAction),
          Semantics(
            liveRegion: true,
            child: Row(
              children: [
                const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(l10n.aiAdviceProgress)),
              ],
            ),
          ),
        ],
      ),
    };
  }

  String _failureText(BuildContext context, AppLocalizations l10n) =>
      switch (controller.failure) {
        AiAdviceFailure.quotaExhausted ||
        AiAdviceFailure.quotaExhaustedUpgrade => _quotaText(context, l10n),
        _ => _otherFailureText(l10n),
      };

  /// US-AI5: how much was used and when it resets (Mexico City day).
  String _quotaText(BuildContext context, AppLocalizations l10n) {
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
  static DateTime _mexicoCityDay(DateTime instant) =>
      instant.toUtc().subtract(const Duration(hours: 6));

  String _otherFailureText(AppLocalizations l10n) =>
      switch (controller.failure) {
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
}

class _Result extends StatelessWidget {
  const new({required this.advice});

  final DeductibilityAdvice advice;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return _Sheet(
      children: [
        Text(l10n.aiAdviceAction, style: theme.textTheme.labelLarge),
        const SizedBox(height: 4),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            _verdictText(l10n, advice.verdict),
            style: theme.textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: 12),
        for (final reason in advice.reasons) _Bullet(reason),
        if (advice.conditions.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(l10n.aiAdviceConditions, style: theme.textTheme.titleSmall),
          for (final condition in advice.conditions) _Bullet(condition),
        ],
        if (advice.legalBasis.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            l10n.aiAdviceLegalBasis(advice.legalBasis),
            style: theme.textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 12),
        Text(advice.legend, style: theme.textTheme.bodySmall),
        if (advice.source == DeductibilityAdviceSource.rulesAi) ...[
          const SizedBox(height: 8),
          Text(
            l10n.aiAdviceQuota(advice.quota.used, advice.quota.limit),
            style: theme.textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 12),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.aiAdviceClose),
        ),
      ],
    );
  }

  static String _verdictText(
    AppLocalizations l10n,
    DeductibilityAdviceVerdict verdict,
  ) => switch (verdict) {
    DeductibilityAdviceVerdict.deducible => l10n.aiAdviceVerdictDeducible,
    DeductibilityAdviceVerdict.parcial => l10n.aiAdviceVerdictParcial,
    DeductibilityAdviceVerdict.noDeducible => l10n.aiAdviceVerdictNoDeducible,
    DeductibilityAdviceVerdict.incierto => l10n.aiAdviceVerdictIncierto,
    _ => l10n.aiAdviceVerdictIncierto,
  };
}

class _Message extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => _Sheet(
    children: [
      _Title(AppLocalizations.of(context).aiAdviceAction),
      Text(text),
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(AppLocalizations.of(context).aiAdviceClose),
      ),
    ],
  );
}

/// Scrollable so the copy stays readable at 200 % text scale.
class _Sheet extends StatelessWidget {
  const new({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}

class _Title extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleLarge),
    ),
  );
}

class _Bullet extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ExcludeSemantics(child: Text('•  ')),
        Expanded(child: Text(text)),
      ],
    ),
  );
}
