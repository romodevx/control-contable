import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/redesign_switch.dart';
import 'package:control_contable/core/widgets/cobalto/step_header.dart';
import 'package:control_contable/features/taxpayers/application/regime_wizard.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Height of the progress rule.
const double _progressHeight = 4;

/// The top of an onboarding step: where the user is ("Paso 2 de 4" and a
/// segmented rule), the step's title (a heading for screen readers), and
/// an optional plain explanation. With `module_redesign_cobalto` on, the
/// progress is the [CobaltoStepHeader] and the explanation is muted
/// (RD-10.2); the back control lives in the page header.
class StepHeader extends ConsumerWidget {
  /// The header of [flow]'s current step, titled [title].
  const new({required this.flow, required this.title, this.intro, super.key});

  /// The wizard, for the step number.
  final RegimeWizard flow;

  /// The step's title.
  final String title;

  /// What the step asks for, in plain words.
  final String? intro;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final number = flow.stepNumber;
    if (watchRedesign(ref)) return _cobalto(context, number);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (number != null) ...[
          Text(
            AppLocalizations.of(context)
                .onboardingProgress(number, flow.totalSteps),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.xs),
          ExcludeSemantics(
            child: _SegmentedProgress(done: number, total: flow.totalSteps),
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
        Semantics(
          header: true,
          child: Text(title, style: theme.textTheme.headlineMedium),
        ),
        if (intro case final intro?) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(intro, style: theme.textTheme.bodyMedium),
        ],
      ],
    );
  }

  Widget _cobalto(BuildContext context, int? number) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (number != null) ...[
          CobaltoStepHeader(step: number, total: flow.totalSteps),
          const SizedBox(height: AppSpacing.lg),
        ],
        Semantics(header: true, child: Text(title, style: text.headlineMedium)),
        if (intro case final intro?) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            intro,
            style: text.bodyMedium?.copyWith(
              color: context.tokens.colors.muted,
            ),
          ),
        ],
      ],
    );
  }
}

/// One segment per step, filled up to the current one: the rule says
/// where the user is without counting.
class _SegmentedProgress extends StatelessWidget {
  const new({required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final colors = context.tokens.colors;
    return Row(
      children: [
        for (var step = 1; step <= total; step++) ...[
          if (step > 1) const SizedBox(width: AppSpacing.xxs),
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              height: _progressHeight,
              decoration: BoxDecoration(
                color: step <= done ? colors.primary : colors.border,
                borderRadius: BorderRadius.circular(_progressHeight / 2),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
