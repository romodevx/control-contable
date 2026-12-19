import 'dart:async';

import 'package:control_contable/api/generated/models/deductibility_advice.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_request.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_source.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_verdict.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/core/widgets/cobalto/redesign_switch.dart';
import 'package:control_contable/features/ai_assist/application/ai_advice_controller.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:control_contable/features/ai_assist/presentation/advice_fundamento.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_failure_text.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_privacy_link.dart';
import 'package:control_contable/features/ai_assist/presentation/cobalto/ai_advice_cobalto.dart';
import 'package:control_contable/features/ai_assist/presentation/cobalto/ai_consent_cobalto.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Flag-gated "¿Es deducible?" entry of the expense form (US-AI4).
///
/// [request] reads the form facts when tapped; `null` means they are
/// incomplete and the sheet says what is missing without calling the API.
///
/// With the Cobalto redesign on, the answer is inline
/// ([CobaltoAdviceBlock], RD-6.3) and the notice opens as the Cobalto
/// sheet; the controller, the API calls and the copy are the same.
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

  /// Whether the Cobalto redesign was on at the last build.
  bool _cobalto = false;

  /// The inline ask lacked facts (Cobalto).
  bool _missingFacts = false;

  /// The Cobalto notice is open.
  bool _consentOpen = false;

  @override
  void initState() {
    super.initState();
    // Created eagerly: a lazy field would first touch `ref` in dispose().
    _controller = AiAdviceController(
      repository: ref.read(aiAssistRepositoryProvider),
    )..addListener(_onStatus);
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_onStatus)
      ..dispose();
    super.dispose();
  }

  /// Cobalto: asks inline, or says which facts are missing.
  void _askInline() {
    final request = widget.request();
    setState(() => _missingFacts = request == null);
    if (request == null) return;
    unawaited(_controller.ask(taxpayerId: widget.taxpayerId, request: request));
  }

  /// Cobalto: the server asked for consent, so the notice opens.
  void _onStatus() {
    if (!_cobalto || _consentOpen || !mounted) return;
    if (_controller.status != AiAdviceStatus.needsConsent) return;
    unawaited(_showConsent());
  }

  Future<void> _showConsent() async {
    _consentOpen = true;
    var accepted = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => CobaltoAiConsent(
        body: AppLocalizations.of(sheetContext).aiAdvicePrivacyBody,
        onAccept: () {
          accepted = true;
          Navigator.of(sheetContext).pop();
          unawaited(_controller.acceptConsentAndContinue());
        },
        onCancel: () => Navigator.of(sheetContext).pop(),
      ),
    );
    _consentOpen = false;
    if (!accepted) _controller.cancelConsent();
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
    _cobalto = watchRedesign(ref);
    if (_cobalto) {
      return CobaltoAdviceBlock(
        controller: _controller,
        onAsk: _askInline,
        missingFacts: _missingFacts,
      );
    }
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
              aiAdviceFailureText(context, controller),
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
        ?AdviceActivityLine.maybe(advice.activityLink),
        if (advice.conditions.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(l10n.aiAdviceConditions, style: theme.textTheme.titleSmall),
          for (final condition in advice.conditions) _Bullet(condition),
        ],
        if (advice.citations case final citations?
            when citations.isNotEmpty) ...[
          const SizedBox(height: 12),
          AdviceFundamento(
            citations: citations,
            corpusVersion: advice.corpusVersion,
          ),
        ] else if (advice.legalBasis.isNotEmpty) ...[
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
