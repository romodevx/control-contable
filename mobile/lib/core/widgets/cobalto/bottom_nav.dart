import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/text_weight.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// The five slots of the Cobalto bottom nav, in order. [CobaltoBottomNav]
/// draws and reports slots; the shell maps them to its branches.
enum CobaltoNavSlot {
  /// Inicio.
  inicio,

  /// Movimientos (incomes and expenses).
  movimientos,

  /// The central capture action.
  capturar,

  /// Anual.
  anual,

  /// Ajustes.
  ajustes,
}

/// How far the central button rises above the bar.
const double _raise = 22;

/// Diameter of the central button (artboard).
const double _captureDiameter = 58;

/// Width of the marigold ring.
const double _ringWidth = 3;

/// Width of the surface halo separating the ring from the bar.
const double _haloWidth = 4;

/// Icon size of a regular slot.
const double _iconSize = 24;

/// Icon size inside the central button.
const double _captureIconSize = 28;

/// Selected-slot indicator: a short bar above the icon.
const Size _indicatorSize = Size(20, 3);

/// Labels grow with the system text scale up to this factor; beyond it
/// five labels cannot share 390 px, and the slots' semantics labels carry
/// the words in full for screen readers and large-content tools.
const double _maxLabelScale = 1.3;

/// The Cobalto bottom navigation (PLAN-redesign-cobalto RD-1.5, ADR-0018):
/// Inicio · Movimientos · Capturar · Anual · Ajustes, with Capturar as the
/// raised central button wearing the marigold `captureRing`.
///
/// A pure widget: it draws [selected] and reports taps through
/// [onSelected]; routing is the shell's (RD-2). Every slot is a ≥ 48×48
/// button (Android's target, RD-11.1) with its label and selected state
/// for screen readers; the selection also shows as weight, a filled icon
/// and an indicator bar, never by color alone. No badges.
class CobaltoBottomNav extends StatelessWidget {
  /// The nav with [selected] selected.
  const new({required this.selected, required this.onSelected, super.key});

  /// The selected slot.
  final CobaltoNavSlot selected;

  /// Called with the tapped slot.
  final ValueChanged<CobaltoNavSlot> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.tokens.colors;
    final l10n = AppLocalizations.of(context);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: l10n.cobaltoNavLabel,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: _maxLabelScale,
        child: Stack(
          children: [
            Positioned.fill(
              top: _raise,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surface,
                  border: Border(top: BorderSide(color: colors.border)),
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final slot in CobaltoNavSlot.values)
                      Expanded(
                        child: _NavSlot(
                          slot: slot,
                          label: _labelOf(slot, l10n),
                          isSelected: slot == selected,
                          onTap: () => onSelected(slot),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _labelOf(CobaltoNavSlot slot, AppLocalizations l10n) => switch (slot) {
  CobaltoNavSlot.inicio => l10n.cobaltoNavHome,
  CobaltoNavSlot.movimientos => l10n.cobaltoNavMovements,
  CobaltoNavSlot.capturar => l10n.cobaltoNavCapture,
  CobaltoNavSlot.anual => l10n.cobaltoNavAnnual,
  CobaltoNavSlot.ajustes => l10n.cobaltoNavSettings,
};

/// One bottom-nav destination (not the Anual chart month slot in
/// `cobalto_month_bars.dart`, which is a different widget).
class _NavSlot extends StatelessWidget {
  const new({
    required this.slot,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final CobaltoNavSlot slot;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final isCapture = slot == CobaltoNavSlot.capturar;
    final color = isSelected
        ? colors.primary
        : (isCapture ? colors.text : colors.muted);
    final style = Theme.of(context).textTheme.labelSmall
        ?.weighted(
          isSelected ? FontWeight.w700 : FontWeight.w500,
          tokens.typography,
        )
        .copyWith(color: color);
    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppSizes.cobaltoMinTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              // Content sits on the bar's baseline; any extra target height
              // grows upward, invisible, so the drawn nav does not move.
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (isCapture)
                  const _CaptureButton()
                else ...[
                  _Indicator(visible: isSelected, color: color),
                  const SizedBox(height: AppSpacing.xxs),
                  Icon(
                    _iconOf(slot, filled: isSelected),
                    size: _iconSize,
                    color: color,
                  ),
                ],
                const SizedBox(height: AppSpacing.xxs / 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label, style: style, maxLines: 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static IconData _iconOf(CobaltoNavSlot slot, {required bool filled}) =>
      switch (slot) {
        CobaltoNavSlot.inicio => filled ? Icons.home : Icons.home_outlined,
        CobaltoNavSlot.movimientos => Icons.swap_vert,
        CobaltoNavSlot.capturar => Icons.add,
        CobaltoNavSlot.anual =>
          filled ? Icons.bar_chart : Icons.insert_chart_outlined,
        CobaltoNavSlot.ajustes => filled ? Icons.tune : Icons.tune_outlined,
      };
}

class _Indicator extends StatelessWidget {
  const new({required this.visible, required this.color});

  final bool visible;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
    size: _indicatorSize,
    child: visible
        ? DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(_indicatorSize.height),
            ),
          )
        : null,
  );
}

/// The raised cobalt disc with the marigold ring and a surface halo.
class _CaptureButton extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final colors = context.tokens.colors;
    return SizedBox.square(
      key: const ValueKey('capture-button'),
      dimension: _captureDiameter + _haloWidth * 2,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: colors.surface,
        ),
        child: Padding(
          padding: const EdgeInsets.all(_haloWidth),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.primary,
              border: Border.all(color: colors.captureRing, width: _ringWidth),
            ),
            child: Icon(
              Icons.add,
              size: _captureIconSize,
              color: colors.onPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
