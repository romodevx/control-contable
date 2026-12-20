import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/text_weight.dart';
import 'package:control_contable/features/subscriptions/domain/plan_pricing.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Corner radius of a plan card (Planes artboard).
const double _cardRadius = 20;

/// Border width of a plan card; the selected one is drawn in the primary.
const double _borderWidth = 2;

/// Size of the radio mark and of its inner dot.
const double _markSize = 24;
const double _dotSize = 12;

/// Above this text scale the price moves under the name, so a large text
/// wraps instead of squeezing the name (RD-11.1, ×2).
const double _stackedTextScale = 1.3;

/// One radio card of the Planes list (Planes artboard): the plan's name, a
/// savings badge, a note, and the store price with its period. The whole
/// card is one radio button in the plans group, heard as one phrase.
class PlanCard extends StatelessWidget {
  /// The card of [offer] among [plans], [selected] or not.
  const new({
    required this.offer,
    required this.plans,
    required this.selected,
    required this.onSelect,
    super.key,
  });

  /// The plan.
  final PlanOffer offer;

  /// Every plan offered, to compute the savings.
  final List<PlanOffer> plans;

  /// Whether it is the chosen plan.
  final bool selected;

  /// Chooses it.
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final text = Theme.of(context).textTheme;
    final name = planName(offer.period, l10n);
    final note = _note(l10n);
    final per = _per(l10n);
    final savings = switch (savingsPercent(offer, plans)) {
      final percent? => l10n.planSavings(percent),
      null => null,
    };
    final stacked =
        MediaQuery.textScalerOf(context).scale(1) > _stackedTextScale;
    final heading = Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xxs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          name,
          style: text.bodyLarge?.weighted(FontWeight.w600, tokens.typography),
        ),
        if (savings != null) _SavingsBadge(savings),
      ],
    );
    final detail = Text(
      note,
      style: text.bodyMedium?.copyWith(color: colors.muted),
    );
    final price = Column(
      crossAxisAlignment: stacked
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: [
        Text(
          offer.priceString,
          style: text.headlineMedium?.weighted(
            FontWeight.w800,
            tokens.typography,
          ),
        ),
        Text(per, style: text.bodyMedium?.copyWith(color: colors.muted)),
      ],
    );
    return Semantics(
      container: true,
      inMutuallyExclusiveGroup: true,
      checked: selected,
      label: [name, '${offer.priceString} $per', note, ?savings].join('. '),
      onTap: onSelect,
      excludeSemantics: true,
      child: Material(
        color: selected ? colors.legendBg : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_cardRadius),
          side: BorderSide(
            color: selected ? colors.primary : colors.border,
            width: _borderWidth,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onSelect,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              spacing: AppSpacing.sm,
              crossAxisAlignment: stacked
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: [
                _RadioMark(selected: selected),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [heading, detail, if (stacked) price],
                  ),
                ),
                if (!stacked) price,
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _note(AppLocalizations l10n) => switch (offer.period) {
    PlanPeriod.yearly => l10n.planNoteMonthlyEquivalent(
      formatMoney(monthlyEquivalentMicros(offer), offer.currencyCode),
    ),
    PlanPeriod.weekly || PlanPeriod.monthly => l10n.planNoteCancelAnytime,
  };

  String _per(AppLocalizations l10n) => switch (offer.period) {
    PlanPeriod.weekly => l10n.planPerWeek(offer.currencyCode),
    PlanPeriod.monthly => l10n.planPerMonth(offer.currencyCode),
    PlanPeriod.yearly => l10n.planPerYear(offer.currencyCode),
  };
}

/// The name of a plan renewed every [period] (*Anual*).
String planName(PlanPeriod period, AppLocalizations l10n) => switch (period) {
  PlanPeriod.weekly => l10n.planNameWeekly,
  PlanPeriod.monthly => l10n.planNameMonthly,
  PlanPeriod.yearly => l10n.planNameYearly,
};

class _RadioMark extends StatelessWidget {
  const new({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.tokens.colors;
    return Container(
      width: _markSize,
      height: _markSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? colors.primary : colors.outline,
          width: _borderWidth,
        ),
      ),
      child: selected
          ? Container(
              width: _dotSize,
              height: _dotSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.primary,
              ),
            )
          : null,
    );
  }
}

class _SavingsBadge extends StatelessWidget {
  const new(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.colors.primary,
        borderRadius: BorderRadius.circular(tokens.radii.card),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.xxs / 2,
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.weighted(FontWeight.w600, tokens.typography)
              .copyWith(color: tokens.colors.onPrimary),
        ),
      ),
    );
  }
}
