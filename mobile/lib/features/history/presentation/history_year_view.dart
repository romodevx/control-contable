import 'package:control_contable/api/generated/models/disclaimer.dart';
import 'package:control_contable/api/generated/models/disclaimer_severity.dart';
import 'package:control_contable/api/generated/models/history_month.dart';
import 'package:control_contable/api/generated/models/history_year.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/history/presentation/history_month_opener.dart';
import 'package:control_contable/features/history/presentation/history_month_tile.dart';
import 'package:control_contable/features/history/presentation/history_states.dart';
import 'package:control_contable/features/history/presentation/history_year_totals.dart';
import 'package:control_contable/features/tax_engine/presentation/estimate_notices.dart';
import 'package:control_contable/features/tax_engine/tax_engine_routes.dart';
import 'package:flutter/material.dart';

/// A loaded fiscal year, in reading order (MODULE-history §6): the strong
/// CPA banner, the year totals, the mandatory legend, the warnings, every
/// month (newest first), then the informational disclaimers.
///
/// Coming back from a month, the year is read again and the month's new
/// state ("Visto …") is announced politely once it arrives (§6).
class HistoryYearView extends StatefulWidget {
  /// Shows [year]; [onReturn] reads it again after a month or one of its
  /// record lists was opened.
  const new({required this.year, required this.onReturn, super.key});

  /// The year shown.
  final HistoryYear year;

  /// Called when the user comes back from a month or a record list.
  final VoidCallback onReturn;

  @override
  State<HistoryYearView> createState() => _HistoryYearViewState();
}

class _HistoryYearViewState extends State<HistoryYearView>
    with HistoryMonthOpener<HistoryYearView> {
  HistoryYear get year => widget.year;

  @override
  HistoryYear get shownYear => widget.year;

  @override
  VoidCallback get readYearAgain => widget.onReturn;

  @override
  void didUpdateWidget(HistoryYearView oldWidget) {
    super.didUpdateWidget(oldWidget);
    announceReturnOnNewYear(oldWidget.year);
  }

  @override
  Widget build(BuildContext context) {
    if (isHistoryYearEmpty(year)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.md,
        children: [
          HistoryEmpty(onOpen: openFromYear),
          EstimateLegend(text: year.legend),
        ],
      );
    }
    final strong = _bySeverity(DisclaimerSeverity.strong);
    final warnings = _bySeverity(DisclaimerSeverity.warning);
    final notes = year.disclaimers.where(
      (d) =>
          d.severity == DisclaimerSeverity.info ||
          d.severity == DisclaimerSeverity.$unknown,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.md,
      children: [
        for (final (index, disclaimer) in strong.indexed)
          CpaReviewBanner(
            key: index == 0 ? const ValueKey('history-cpa-banner') : null,
            disclaimer: disclaimer,
          ),
        HistoryYearTotalsCard(totals: year.yearTotals),
        EstimateLegend(text: year.legend),
        for (final disclaimer in warnings)
          DisclaimerWarning(disclaimer: disclaimer),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final month in year.months)
              HistoryMonthTile(
                key: ValueKey('history-month-${month.period}'),
                month: month,
                onOpen: () => openFromYear(
                  TaxEngineRoutes.estimateOf(month.period),
                  announcing: month.period,
                ),
                onOpenRecords: openFromYear,
              ),
          ],
        ),
        for (final disclaimer in notes) DisclaimerNote(disclaimer: disclaimer),
      ],
    );
  }

  Iterable<Disclaimer> _bySeverity(DisclaimerSeverity severity) =>
      year.disclaimers.where((d) => d.severity == severity);
}

/// A year with nothing to show (§7): no month has records and no month
/// has a figure. `has_records` counts only the enabled record modules
/// (§3) while every figure comes from all the records, so with a record
/// module off a month can have a figure and no records: it is shown.
bool isHistoryYearEmpty(HistoryYear year) =>
    year.months.every((month) => !month.hasRecords && !_hasFigure(month));

bool _hasFigure(HistoryMonth month) {
  final tax = month.tax;
  return tax != null &&
      (tax.totalPayableRoundedCents != 0 || tax.ivaInFavorCents != 0);
}
