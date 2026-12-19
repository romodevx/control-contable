import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/text_weight.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Height of a progress segment (onboarding artboards).
const double _barHeight = 6;

/// Gap between progress segments.
const double _barGap = 6;

/// The header of a multi-step flow (onboarding "Paso 2 de 3",
/// PLAN-redesign-cobalto RD-1.4): an optional back button, the step in
/// words, and a bar with one segment per step, filled up to [step].
///
/// The words carry the progress (the bar repeats it for sighted users and
/// is hidden from screen readers, so it is read once). [step] counts from 1.
class CobaltoStepHeader extends StatelessWidget {
  /// The header at [step] of [total].
  const new({required this.step, this.total = 3, this.onBack, super.key})
    : assert(step >= 1 && step <= total, 'step counts 1..total');

  /// The current step, from 1.
  final int step;

  /// How many steps the flow has.
  final int total;

  /// Goes back one step; no back button when `null`.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final l10n = AppLocalizations.of(context);
    final onBack = this.onBack;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (onBack != null)
              IconButton(
                onPressed: onBack,
                icon: Icon(
                  Icons.arrow_back_ios_new,
                  semanticLabel: step > 1
                      ? l10n.cobaltoStepBack(step - 1)
                      : l10n.cobaltoStepBackFirst,
                ),
              ),
            Expanded(
              child: Text(
                l10n.cobaltoStepOf(step, total),
                style: Theme.of(context).textTheme.bodySmall
                    ?.weighted(FontWeight.w600, tokens.typography),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xxs),
        ExcludeSemantics(
          child: Row(
            key: const ValueKey('step-progress'),
            children: [
              for (var index = 1; index <= total; index++) ...[
                if (index > 1) const SizedBox(width: _barGap),
                Expanded(
                  child: SizedBox(
                    height: _barHeight,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: index <= step
                            ? tokens.colors.primary
                            : tokens.colors.border,
                        borderRadius: BorderRadius.circular(_barHeight / 2),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
