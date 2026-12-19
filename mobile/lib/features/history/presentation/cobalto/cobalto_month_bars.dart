import 'package:control_contable/api/generated/models/history_month.dart';
import 'package:control_contable/api/generated/models/history_year.dart';
import 'package:control_contable/core/records/record_month.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/features/history/presentation/history_month_labels.dart';
import 'package:control_contable/features/tax_engine/domain/money_format.dart';
import 'package:control_contable/features/tax_engine/presentation/status_chip.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Months in a fiscal year.
const int _monthsInYear = 12;

/// Height of the bars' plot area (artboard Anual: 150 px).
const double _plotHeight = 150;

/// Width of one bar (artboard: 18 px).
const double _barWidth = 18;

/// Height of the smallest drawn bar, so a tiny figure still shows.
const double _minBarHeight = 4;

/// Top corners of a bar (artboard: 6 px).
const double _barRadius = 6;

/// Size of the changed mark over a bar and of the legend swatch.
const double _markSize = 12;

/// Border of a bar (artboard: 1.5 px).
const double _barBorder = 1.5;

/// Opacity of an estimated bar's fill over the surface.
const double _estimateFillAlpha = 0.14;

/// The Anual chart (PLAN-redesign-cobalto RD-8.1): the highlighted month
/// (the current one, else the newest with a figure) with its server total
/// and due date, then one bar per month of the fiscal year, January to
/// December, each the month's estimated ISR + IVA from History.
///
/// Every bar is "Estimado" (plan Q3: no paid ledger exists yet). Amounts
/// are the server's `total_payable_rounded_cents`, only formatted; a bar's
/// height is that figure scaled to the tallest one (drawing, not money).
/// Tapping a bar opens its month ([onOpen]). The bars are one image to a
/// screen reader: the "Por mes" list carries every month as a target.
class CobaltoMonthBars extends StatelessWidget {
  /// The chart of [year]; [onOpen] opens a month by its period.
  const new({required this.year, required this.onOpen, super.key});

  /// The year shown.
  final HistoryYear year;

  /// Opens the month of a period (`YYYY-MM`).
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final highlight = _highlightOf(year.months);
    final byPeriod = {for (final month in year.months) month.period: month};
    final tallest = year.months.fold(0, (top, month) {
      final total = month.tax?.totalPayableRoundedCents ?? 0;
      return total > top ? total : top;
    });
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.colors.surface,
        border: Border.all(color: tokens.colors.border),
        borderRadius: BorderRadius.circular(tokens.radii.card),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (highlight != null)
              Semantics(container: true, child: _Highlight(month: highlight)),
            const SizedBox(height: AppSpacing.sm),
            Semantics(
              container: true,
              label: l10n.cobaltoAnnualChart,
              excludeSemantics: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var number = 1; number <= _monthsInYear; number++)
                    Expanded(
                      child: _MonthSlot(
                        number: number,
                        month: byPeriod[_periodOf(year.fiscalYear, number)],
                        tallestCents: tallest,
                        isHighlighted:
                            highlight?.period ==
                            _periodOf(year.fiscalYear, number),
                        onOpen: onOpen,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            ExcludeSemantics(child: _Legend(text: l10n.cobaltoAnnualEstimated)),
          ],
        ),
      ),
    );
  }

  /// The current month, else the newest with a figure, else the newest.
  static HistoryMonth? _highlightOf(List<HistoryMonth> months) =>
      months.where((m) => m.isCurrent).firstOrNull ??
      (months.where((m) => m.tax != null).toList()
            ..sort((a, b) => b.period.compareTo(a.period)))
          .firstOrNull ??
      months.firstOrNull;

  static String _periodOf(int fiscalYear, int month) =>
      '$fiscalYear-${month.toString().padLeft(2, '0')}';
}

/// The highlighted month: its name, its server total and its due date.
class _Highlight extends StatelessWidget {
  const new({required this.month});

  final HistoryMonth month;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.tokens.colors;
    final text = Theme.of(context).textTheme;
    final labels = HistoryMonthLabels(context, month);
    final tax = month.tax;
    final muted = text.bodyMedium?.copyWith(color: colors.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.xxs,
      children: [
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xxs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(labels.name, style: muted),
            if (month.isCurrent)
              StatusChip(label: l10n.historyCurrentMonth, color: colors.muted),
          ],
        ),
        if (tax == null)
          Text(l10n.cobaltoAnnualMonthNoFigure, style: text.titleLarge)
        else ...[
          Text(
            formatMoney(tax.totalPayableRoundedCents),
            style: text.headlineMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            l10n.cobaltoAnnualMonthDue(parseBusinessDate(month.dueDate)),
            style: muted,
          ),
        ],
      ],
    );
  }
}

/// One month of the chart: the changed mark, the bar (or nothing when the
/// month has no figure or is not in the year yet) and its initial.
class _MonthSlot extends StatelessWidget {
  const new({
    required this.number,
    required this.month,
    required this.tallestCents,
    required this.isHighlighted,
    required this.onOpen,
  });

  final int number;
  final HistoryMonth? month;
  final int tallestCents;
  final bool isHighlighted;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final text = Theme.of(context).textTheme;
    final month = this.month;
    final locale = Localizations.localeOf(context).toString();
    final initial = DateFormat(
      'LLLLL',
      locale,
    ).format(DateTime(2000, number)).toUpperCase();
    final isChanged =
        month != null && HistoryMonthLabels(context, month).marker != null;
    final plot = SizedBox(
      height: _plotHeight,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: _Bar(
          heightFactor: _heightFactor(month),
          isHighlighted: isHighlighted,
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: _markSize,
          child: isChanged
              ? Icon(
                  Icons.update_rounded,
                  size: _markSize,
                  color: colors.legendText,
                )
              : null,
        ),
        if (month == null)
          plot
        else
          InkWell(
            key: ValueKey('anual-bar-${month.period}'),
            onTap: () => onOpen(month.period),
            borderRadius: BorderRadius.circular(tokens.radii.control),
            child: plot,
          ),
        Divider(height: 1, color: colors.border),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          initial,
          style: text.labelSmall?.copyWith(
            color: isHighlighted ? colors.text : colors.muted,
            fontWeight: isHighlighted ? FontWeight.w700 : null,
          ),
        ),
      ],
    );
  }

  /// The month's share of the tallest figure; `null` draws no bar.
  double? _heightFactor(HistoryMonth? month) {
    final total = month?.tax?.totalPayableRoundedCents;
    if (total == null || tallestCents == 0) return null;
    return total / tallestCents;
  }
}

/// A bar: an estimate is a tinted fill with a cobalt edge, the highlighted
/// one a full cobalt fill.
class _Bar extends StatelessWidget {
  const new({required this.heightFactor, required this.isHighlighted});

  final double? heightFactor;
  final bool isHighlighted;

  @override
  Widget build(BuildContext context) {
    final factor = heightFactor;
    if (factor == null) return const SizedBox.shrink();
    final primary = context.tokens.colors.primary;
    final height = factor * _plotHeight;
    return Container(
      width: _barWidth,
      height: height < _minBarHeight ? _minBarHeight : height,
      decoration: BoxDecoration(
        color: isHighlighted
            ? primary
            : primary.withValues(alpha: _estimateFillAlpha),
        border: Border.all(color: primary, width: _barBorder),
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(_barRadius),
        ),
      ),
    );
  }
}

/// "Estimado" with its swatch: what every bar is.
class _Legend extends StatelessWidget {
  const new({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.tokens.colors;
    return Row(
      spacing: AppSpacing.xs,
      children: [
        Container(
          width: _markSize,
          height: _markSize,
          decoration: BoxDecoration(
            color: colors.primary.withValues(alpha: _estimateFillAlpha),
            border: Border.all(color: colors.primary, width: _barBorder),
            borderRadius: BorderRadius.circular(_markSize / 4),
          ),
        ),
        Flexible(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.muted),
          ),
        ),
      ],
    );
  }
}
