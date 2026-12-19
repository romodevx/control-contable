import 'package:control_contable/core/forms/money.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Weight of the hero amount (artboard Inicio: Bricolage Grotesque 800).
const FontWeight _amountWeight = FontWeight.w800;

/// Tracking of the hero amount, as a fraction of its size (−0.03 em).
const double _amountTracking = -0.03;

/// One figure under the hero amount ("ISR $1,875.00"), from the server.
@immutable
class HeroChip {
  /// A chip reading [label] and the server's [amountCents].
  const new({required this.label, required this.amountCents});

  /// What the figure is ("ISR", "IVA").
  final String label;

  /// The server's amount in integer centavos; never computed here.
  final int amountCents;
}

/// The Cobalto hero card (PLAN-redesign-cobalto RD-1.1): a deep cobalt
/// block with [label], the server's total split into big pesos and small
/// cents, and the [chips] that make it up. A [badge] ("Incompleto") sits
/// over the label and is read with the amount; [notes] follow the chips.
///
/// Every amount comes from the server in centavos and is only formatted
/// here. Each amount is read as one phrase ("A pagar este mes: 7,660 pesos
/// con 60 centavos"). At 200% text the amount scales down to the card's
/// width instead of clipping, and the chips wrap.
class CobaltoHeroCard extends StatelessWidget {
  /// Creates the hero for [amountCents] under [label].
  const new({
    required this.label,
    required this.amountCents,
    this.chips = const [],
    this.onDetail,
    this.detailLabel,
    this.badge,
    this.notes = const [],
    super.key,
  });

  /// Key of the split amount.
  static const ValueKey<String> amountKey = ValueKey('cobalto-hero-amount');

  /// Key of the "Detalle" action.
  static const ValueKey<String> detailKey = ValueKey('cobalto-hero-detail');

  /// What the total is ("A pagar este mes").
  final String label;

  /// The server's total in integer centavos.
  final int amountCents;

  /// The figures under the total (ISR, IVA), in order.
  final List<HeroChip> chips;

  /// Opens the estimate detail; no "Detalle" action when `null`.
  final VoidCallback? onDetail;

  /// The detail action's words; "Detalle" when `null`.
  final String? detailLabel;

  /// A status over the label ("Incompleto"); none when `null`.
  final String? badge;

  /// Short lines under the chips, top to bottom.
  final List<String> notes;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final text = Theme.of(context).textTheme;
    final badge = this.badge;
    final heading = badge == null ? label : '$label, $badge';
    final noteStyle = text.bodySmall?.copyWith(color: colors.heroMuted);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.heroBg,
        borderRadius: BorderRadius.circular(tokens.radii.card),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.md,
          AppSpacing.lg,
          AppSpacing.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              label: '$heading: ${spokenMoney(amountCents)}',
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpacing.xs,
                children: [
                  if (badge != null) _Badge(text: badge),
                  Text(
                    label,
                    style: text.bodyMedium?.copyWith(color: colors.heroMuted),
                  ),
                  _SplitAmount(amountCents: amountCents),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Divider(height: 1, color: colors.heroTint),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final chip in chips) _Chip(chip: chip),
                if (onDetail case final open?)
                  TextButton(
                    key: detailKey,
                    onPressed: open,
                    style: TextButton.styleFrom(
                      foregroundColor: colors.heroText,
                      textStyle: text.labelLarge,
                    ),
                    child: Text(
                      detailLabel ??
                          AppLocalizations.of(context).cobaltoHeroDetail,
                    ),
                  ),
              ],
            ),
            for (final note in notes)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(note, style: noteStyle),
              ),
          ],
        ),
      ),
    );
  }
}

/// A status on a tinted pill over the hero label.
class _Badge extends StatelessWidget {
  const new({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.colors.heroTint,
        borderRadius: BorderRadius.circular(tokens.radii.control),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.xxs,
        ),
        child: Text(
          text,
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(color: tokens.colors.heroText),
        ),
      ),
    );
  }
}

/// `$7,660` big, `.60` small: the formatted server amount split at its
/// decimal point, in the display face with tabular figures.
class _SplitAmount extends StatelessWidget {
  const new({required this.amountCents});

  final int amountCents;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final typography = tokens.typography;
    final formatted = formatPesos(amountCents);
    final point = formatted.lastIndexOf('.');
    final pesosStyle = Theme.of(context).textTheme.displayLarge?.copyWith(
      color: tokens.colors.heroText,
      fontWeight: _amountWeight,
      fontVariations: typography.variableWeight
          ? [FontVariation('wght', _amountWeight.value.toDouble())]
          : null,
      letterSpacing: typography.hero * _amountTracking,
      height: 1,
    );
    return FittedBox(
      key: CobaltoHeroCard.amountKey,
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: formatted.substring(0, point), style: pesosStyle),
            TextSpan(
              text: formatted.substring(point),
              style: pesosStyle?.copyWith(
                fontSize: typography.page,
                color: tokens.colors.heroMuted,
                letterSpacing: 0,
              ),
            ),
          ],
        ),
        maxLines: 1,
      ),
    );
  }
}

/// One figure on a tinted pill: its label over the server amount, read
/// as one phrase.
class _Chip extends StatelessWidget {
  const new({required this.chip});

  final HeroChip chip;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final text = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      label: '${chip.label}: ${spokenMoney(chip.amountCents)}',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.heroTint,
          borderRadius: BorderRadius.circular(tokens.radii.control),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                chip.label,
                style: text.labelSmall?.copyWith(color: colors.heroMuted),
              ),
              Text(
                formatPesos(chip.amountCents),
                style: text.titleMedium?.copyWith(color: colors.heroText),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
