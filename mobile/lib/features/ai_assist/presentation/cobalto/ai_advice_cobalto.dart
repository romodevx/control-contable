import 'package:control_contable/api/generated/models/deductibility_advice.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_source.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_verdict.dart';
import 'package:control_contable/core/theme/app_colors.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/verdict_pill.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/ai_assist/application/ai_advice_controller.dart';
import 'package:control_contable/features/ai_assist/presentation/advice_fundamento.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_failure_text.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// The inline "¿Es deducible?" answer of the Cobalto expense form and
/// DetalleGasto (PLAN-redesign-cobalto RD-6.3), following [controller].
///
/// It shows only what the advice API returns: the verdict, reasons, the
/// activity link, conditions, the verified citations as "Fundamento"
/// ([AdviceFundamento], LG-3.4) or else the plain legal basis when the
/// server sends one (never one of its own) and the server's legend,
/// tinted, right after the content (§8.1). A missing fact, a spent quota
/// or an error keep the AI epic's copy; asking is the only way to call
/// the API.
class CobaltoAdviceBlock extends StatelessWidget {
  /// The block of [controller]; [onAsk] asks with the current facts.
  const new({
    required this.controller,
    required this.onAsk,
    this.missingFacts = false,
    super.key,
  });

  /// Key of the answer's column.
  static const Key answerKey = ValueKey('ai-advice-answer');

  /// Key of the answer's content (verdict to legal basis), the block the
  /// legend follows.
  static const Key basisKey = ValueKey('ai-advice-basis');

  /// The advice being shown.
  final AiAdviceController controller;

  /// Asks for advice on the current facts.
  final VoidCallback onAsk;

  /// The last ask lacked facts: say which instead of calling the API.
  final bool missingFacts;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final l10n = AppLocalizations.of(context);
      final ask = _AskButton(onPressed: onAsk);
      return switch (controller.status) {
        AiAdviceStatus.loading => _AdviceProgress(l10n.aiAdviceProgress),
        AiAdviceStatus.complete when controller.result != null => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.sm,
          children: [
            _Answer(advice: controller.result!),
            ask,
          ],
        ),
        AiAdviceStatus.failed => _Failure(controller: controller, ask: ask),
        _ => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.xs,
          children: [if (missingFacts) Text(l10n.aiAdviceMissingFacts), ask],
        ),
      };
    },
  );
}

/// "Preguntar a la IA".
class _AskButton extends StatelessWidget {
  const new({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: OutlinedButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.auto_awesome),
      label: Text(AppLocalizations.of(context).cobaltoAdviceAsk),
    ),
  );
}

/// "Revisando tu gasto…" with a small spinner, announced.
class _AdviceProgress extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Row(
      spacing: AppSpacing.sm,
      children: [
        const SizedBox.square(
          dimension: AppSpacing.lg,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        Expanded(child: Text(text)),
      ],
    ),
  );
}

/// The failure copy, announced, and a retry when it makes sense.
class _Failure extends StatelessWidget {
  const new({required this.controller, required this.ask});

  final AiAdviceController controller;
  final Widget ask;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.xs,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            aiAdviceFailureText(context, controller),
            key: const Key('ai-advice-failure'),
          ),
        ),
        if (controller.canRetry)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: controller.retry,
              child: Text(l10n.aiScanRetry),
            ),
          )
        else
          ask,
      ],
    );
  }
}

/// The server's answer: verdict, reasons, conditions and legal basis,
/// then its legend, then the AI quota when the AI was used.
class _Answer extends StatelessWidget {
  const new({required this.advice});

  final DeductibilityAdvice advice;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.tokens.colors;
    final text = Theme.of(context).textTheme;
    final muted = text.bodyMedium?.copyWith(color: colors.muted);
    final (:label, :icon, :color) = _verdict(l10n, colors);
    return Column(
      key: CobaltoAdviceBlock.answerKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.sm,
      children: [
        Column(
          key: CobaltoAdviceBlock.basisKey,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.xs,
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: CobaltoVerdictPill(
                label: label,
                icon: icon,
                color: color,
                liveRegion: true,
              ),
            ),
            for (final reason in advice.reasons) _Bullet(reason),
            ?AdviceActivityLine.maybe(advice.activityLink),
            if (advice.conditions.isNotEmpty) ...[
              Text(l10n.aiAdviceConditions, style: text.titleSmall),
              for (final condition in advice.conditions) _Bullet(condition),
            ],
            if (advice.citations case final citations?
                when citations.isNotEmpty)
              AdviceFundamento(
                citations: citations,
                corpusVersion: advice.corpusVersion,
              )
            else if (advice.legalBasis.isNotEmpty)
              Text(l10n.aiAdviceLegalBasis(advice.legalBasis), style: muted),
          ],
        ),
        EstimateLegend(text: advice.legend),
        if (advice.source == DeductibilityAdviceSource.rulesAi)
          Text(
            l10n.aiAdviceQuota(advice.quota.used, advice.quota.limit),
            style: muted,
          ),
      ],
    );
  }

  ({String label, IconData icon, Color color}) _verdict(
    AppLocalizations l10n,
    AppColors colors,
  ) => switch (advice.verdict) {
    DeductibilityAdviceVerdict.deducible => (
      label: l10n.aiAdviceVerdictDeducible,
      icon: Icons.check,
      color: colors.favor,
    ),
    DeductibilityAdviceVerdict.parcial => (
      label: l10n.aiAdviceVerdictParcial,
      icon: Icons.rule,
      color: colors.text,
    ),
    DeductibilityAdviceVerdict.noDeducible => (
      label: l10n.aiAdviceVerdictNoDeducible,
      icon: Icons.block,
      color: colors.muted,
    ),
    _ => (
      label: l10n.aiAdviceVerdictIncierto,
      icon: Icons.help_outline,
      color: colors.muted,
    ),
  };
}

/// One reason or condition, its bullet silent.
class _Bullet extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const ExcludeSemantics(child: Text('•  ')),
      Expanded(child: Text(text)),
    ],
  );
}
