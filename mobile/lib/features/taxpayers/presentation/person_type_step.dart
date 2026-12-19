import 'package:control_contable/api/generated/models/person_type.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/redesign_switch.dart';
import 'package:control_contable/features/taxpayers/application/onboarding_flow.dart';
import 'package:control_contable/features/taxpayers/presentation/step_header.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Size of the card's leading icon.
const double _iconSize = 28;

/// Side of the Cobalto card's icon tile.
const double _tileSize = 44;

/// Border widths of a card: resting and chosen.
const double _restingBorder = 1;
const double _chosenBorder = 2;

/// Step 1 (OD-3): persona física or moral, two large choices explained in
/// plain words. Choosing one moves on: one decision, one tap.
///
/// With `module_redesign_cobalto` on it is the Cobalto Alta artboard
/// (RD-10.2): each card leads with an icon tile and ends in a radio mark,
/// and a hint says where to look the answer up. The tap still moves on.
class PersonTypeStep extends ConsumerWidget {
  /// The step of [flow].
  const new({required this.flow, super.key});

  /// The onboarding.
  final OnboardingFlow flow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final isCobalto = watchRedesign(ref);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepHeader(
            flow: flow,
            title: l10n.onboardingPersonTypeTitle,
            intro: l10n.onboardingPersonTypeIntro,
          ),
          const SizedBox(height: AppSpacing.xl),
          _ChoiceCard(
            icon: Icons.person_outline,
            title: l10n.onboardingFisicaTitle,
            body: l10n.onboardingFisicaBody,
            isChosen: flow.personType == PersonType.fisica,
            isCobalto: isCobalto,
            onTap: () => flow.choosePersonType(PersonType.fisica),
          ),
          const SizedBox(height: AppSpacing.md),
          _ChoiceCard(
            icon: Icons.business_outlined,
            title: l10n.onboardingMoralTitle,
            body: l10n.onboardingMoralBody,
            isChosen: flow.personType == PersonType.moral,
            isCobalto: isCobalto,
            onTap: () => flow.choosePersonType(PersonType.moral),
          ),
          if (isCobalto) ...[
            const SizedBox(height: AppSpacing.lg),
            Text(
              l10n.cobaltoPersonTypeHint,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: context.tokens.colors.muted),
            ),
          ],
        ],
      ),
    );
  }
}

/// A large tappable choice: icon, title and explanation. The chosen one
/// (when coming back) has a heavier primary border and a check, and reads
/// as selected.
class _ChoiceCard extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.body,
    required this.isChosen,
    required this.isCobalto,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String body;
  final bool isChosen;
  final bool isCobalto;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(tokens.radii.card),
      side: BorderSide(
        color: isChosen ? colors.primary : colors.outline,
        width: isChosen ? _chosenBorder : _restingBorder,
      ),
    );
    return Semantics(
      button: true,
      selected: isChosen,
      container: true,
      child: Material(
        color: colors.surface,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isCobalto)
                  _IconTile(icon: icon, isChosen: isChosen)
                else
                  Icon(icon, size: _iconSize, color: colors.primary),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleMedium),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(body, style: theme.textTheme.bodyMedium),
                    ],
                  ),
                ),
                if (isCobalto) ...[
                  const SizedBox(width: AppSpacing.xs),
                  // The card already reads as selected or not.
                  ExcludeSemantics(
                    child: Icon(
                      isChosen
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: isChosen ? colors.primary : colors.outline,
                    ),
                  ),
                ] else if (isChosen) ...[
                  const SizedBox(width: AppSpacing.xs),
                  Icon(Icons.check_circle, color: colors.primary),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The Cobalto card's leading icon on a rounded tile, filled when chosen.
class _IconTile extends StatelessWidget {
  const new({required this.icon, required this.isChosen});

  final IconData icon;
  final bool isChosen;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    return SizedBox.square(
      dimension: _tileSize,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isChosen ? colors.primary : colors.bg,
          borderRadius: BorderRadius.circular(tokens.radii.card / 2),
        ),
        child: Icon(
          icon,
          size: _iconSize,
          color: isChosen ? colors.onPrimary : colors.primary,
        ),
      ),
    );
  }
}
