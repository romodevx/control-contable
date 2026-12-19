import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:flutter/material.dart';

/// A Cobalto card of form fields or record facts (AgregarIngreso "Montos",
/// Capturar "¿Es deducible?"): a bordered surface whose [title] heading
/// sits inside, above [children] stacked with the form spacing.
///
/// Unlike `CobaltoSectionCard` (rows split by hairlines, no padding), the
/// fields keep their own labels, help and error text; the card only
/// groups them. Children size themselves, so text scaling grows the card.
class CobaltoFormCard extends StatelessWidget {
  /// A card of [children] under [title].
  const new({required this.title, required this.children, super.key});

  /// The card's heading, announced as one.
  final String title;

  /// The fields, top to bottom.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    // A Material, not a decoration: the choice tiles inside paint their
    // ink on it.
    return Material(
      color: tokens.colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radii.card),
        side: BorderSide(color: tokens.colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final child in children) ...[
              const SizedBox(height: AppSpacing.md),
              child,
            ],
          ],
        ),
      ),
    );
  }
}
