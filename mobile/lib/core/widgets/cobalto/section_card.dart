import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/text_weight.dart';
import 'package:flutter/material.dart';

/// A Cobalto group of rows (Ajustes "Cuenta", a Movimientos day): an
/// optional [title] heading above a bordered surface card whose [children]
/// are separated by hairlines (PLAN-redesign-cobalto RD-1.3).
///
/// The card clips its children to its corners so a row's ink splash stays
/// inside; children size themselves, so text scaling grows the card.
class CobaltoSectionCard extends StatelessWidget {
  /// A card of [children] under [title], when given.
  const new({required this.children, this.title, super.key});

  /// The heading above the card ("Cuenta"); none when `null`.
  final String? title;

  /// The rows, top to bottom.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final title = this.title;
    final card = Material(
      color: tokens.colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radii.card),
        side: BorderSide(color: tokens.colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, child) in children.indexed) ...[
            if (index > 0) const Divider(height: 1),
            child,
          ],
        ],
      ),
    );
    if (title == null) return card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [CobaltoSectionHeading(title), card],
    );
  }
}

/// The small muted heading above a Cobalto card or a day of movements;
/// announced as a heading.
class CobaltoSectionHeading extends StatelessWidget {
  /// A heading reading [text].
  const new(this.text, {super.key});

  /// The heading's words.
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.xxs,
      AppSpacing.sm,
      AppSpacing.xxs,
      AppSpacing.xs,
    ),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall
            ?.weighted(FontWeight.w600, context.tokens.typography),
      ),
    ),
  );
}
