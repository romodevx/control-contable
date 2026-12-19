import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/text_weight.dart';
import 'package:flutter/material.dart';

/// One option of a [CobaltoSegmentedFilter].
@immutable
class CobaltoSegment<T> {
  /// An option reporting [value], reading [label].
  const new({required this.value, required this.label});

  /// What choosing it reports.
  final T value;

  /// Its words ("Ingresos").
  final String label;
}

/// A one-of filter in a track (Movimientos "Todos / Ingresos / Gastos",
/// PLAN-redesign-cobalto RD-1.4), generic over the value it reports.
///
/// The selected segment is a raised surface pill with an outline and a
/// heavier label, so the choice never rests on color alone; each segment
/// is a ≥ 48 px button (Android's target, above iOS's 44) that screen
/// readers hear as selected or not, in one group named [label]. Labels
/// wrap under large text instead of clipping.
class CobaltoSegmentedFilter<T> extends StatelessWidget {
  /// A filter over [segments] with [selected] chosen.
  const new({
    required this.label,
    required this.segments,
    required this.selected,
    required this.onChanged,
    super.key,
  });

  /// What the filter narrows ("Filtrar movimientos"), for screen readers.
  final String label;

  /// The options, left to right.
  final List<CobaltoSegment<T>> segments;

  /// The chosen value.
  final T selected;

  /// Called with the value of the tapped segment.
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Semantics(
      container: true,
      label: label,
      explicitChildNodes: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.colors.bg,
          border: Border.all(color: tokens.colors.border),
          borderRadius: BorderRadius.circular(tokens.radii.card),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xxs),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final cells = [
                for (final (index, segment) in segments.indexed)
                  _Segment(
                    index: index,
                    label: segment.label,
                    isSelected: segment.value == selected,
                    onTap: () => onChanged(segment.value),
                  ),
              ];
              if (!_fitsInRow(context, constraints.maxWidth)) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: cells,
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [for (final cell in cells) Expanded(child: cell)],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Whether every label fits on one line in an equal share of [width],
  /// at the user's text scale and in the selected (heaviest) weight.
  /// O(segments) text layouts per build.
  bool _fitsInRow(BuildContext context, double width) {
    final tokens = context.tokens;
    final style = Theme.of(context).textTheme.bodyMedium
        ?.weighted(_selectedWeight, tokens.typography);
    final share = width / segments.length - _segmentPadding * 2;
    final scaler = MediaQuery.textScalerOf(context);
    return segments.every((segment) {
      final painter = TextPainter(
        text: TextSpan(text: segment.label, style: style),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final fits = painter.width <= share;
      painter.dispose();
      return fits;
    });
  }
}

/// Weight of the selected label (the unselected one is lighter).
const FontWeight _selectedWeight = FontWeight.w700;

/// Weight of an unselected label.
const FontWeight _unselectedWeight = FontWeight.w500;

/// Horizontal padding inside a segment.
const double _segmentPadding = AppSpacing.xs;

class _Segment extends StatelessWidget {
  const new({
    required this.index,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final int index;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final radius = BorderRadius.circular(tokens.radii.button);
    final base = Theme.of(context).textTheme.bodyMedium;
    final style = isSelected
        ? base?.weighted(_selectedWeight, tokens.typography)
        : base
              ?.weighted(_unselectedWeight, tokens.typography)
              .copyWith(color: colors.muted);
    final text = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: _segmentPadding,
        vertical: AppSpacing.xs,
      ),
      child: Center(
        child: Text(label, style: style, textAlign: TextAlign.center),
      ),
    );
    return Semantics(
      button: true,
      selected: isSelected,
      inMutuallyExclusiveGroup: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: kMinInteractiveDimension,
          ),
          child: isSelected
              ? DecoratedBox(
                  key: ValueKey('segment-outline-$index'),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    border: Border.all(color: colors.outline),
                    borderRadius: radius,
                  ),
                  child: text,
                )
              : text,
        ),
      ),
    );
  }
}
