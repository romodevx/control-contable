import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// The mandatory legend ("Esto es un aproximado. No todos los gastos
/// aplican para tu giro comercial.") in its tinted block
/// (docs/design/DIRECTIONS.md): wherever the app speaks of an estimate.
/// Never hidden, never dismissible.
///
/// Next to a server estimate it reads the response's `legend` ([text]),
/// never a client copy (MODULE-tax-engine §2.3); the app's own copy is the
/// fallback where no estimate is loaded.
///
/// Cobalto (RD-1.2) restyles it through the tokens only: the same tinted
/// block, `legendBg` / `legendText`, body size (≥ 14 sp, scaling). Under
/// Cobalto estimates it may add the CPA line ([showCpaNote]); every line
/// on the tint is drawn in `legendText`, never `muted`. Without the CPA
/// line the widget is exactly the old legend.
class EstimateLegend extends StatelessWidget {
  /// Creates the legend reading [text], or the app's copy.
  const new({this.text, this.showCpaNote = false, super.key});

  /// The server's legend.
  final String? text;

  /// Adds "Valídalo con tu contador antes de pagar." under the legend.
  final bool showCpaNote;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final l10n = AppLocalizations.of(context);
    final style = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: colors.legendText);
    final legendText = Text(text ?? l10n.estimateLegend, style: style);
    final legend = DecoratedBox(
      decoration: BoxDecoration(
        color: colors.legendBg,
        borderRadius: BorderRadius.circular(tokens.radii.control),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: showCpaNote
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpacing.xs,
                children: [
                  legendText,
                  _CpaNote(text: l10n.estimateLegendCpaNote, style: style),
                ],
              )
            : legendText,
      ),
    );
    // Its own screen-reader stop: never merged into the figures around it.
    return Semantics(container: true, child: legend);
  }
}

/// The CPA line: a decorative check-shield and the copy, in legend colors.
class _CpaNote extends StatelessWidget {
  const new({required this.text, required this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: AppSpacing.xs,
    children: [
      Icon(
        Icons.verified_user_outlined,
        color: style?.color,
        size: MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 0),
      ),
      Expanded(child: Text(text, style: style)),
    ],
  );
}
