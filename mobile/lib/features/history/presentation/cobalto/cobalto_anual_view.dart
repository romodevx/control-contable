import 'dart:async';

import 'package:control_contable/api/generated/models/disclaimer.dart';
import 'package:control_contable/api/generated/models/disclaimer_severity.dart';
import 'package:control_contable/api/generated/models/history_year.dart';
import 'package:control_contable/api/generated/models/history_year_totals.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/section_card.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/annual/annual_routes.dart';
import 'package:control_contable/features/history/presentation/cobalto/cobalto_month_bars.dart';
import 'package:control_contable/features/history/presentation/history_month_opener.dart';
import 'package:control_contable/features/history/presentation/history_month_tile.dart';
import 'package:control_contable/features/history/presentation/history_states.dart';
import 'package:control_contable/features/history/presentation/history_year_view.dart';
import 'package:control_contable/features/tax_engine/domain/money_format.dart';
import 'package:control_contable/features/tax_engine/presentation/estimate_notices.dart';
import 'package:control_contable/features/tax_engine/tax_engine_routes.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Size of the annual return card's icon tile (artboard: 44 px).
const double _iconTile = 44;

/// A loaded fiscal year as the Cobalto Anual tab draws it
/// (PLAN-redesign-cobalto RD-8.1), in reading order: the strong CPA
/// banner, the month bars, "Impuestos del año", the mandatory legend right
/// under those figures (§8.1), the warnings, the annual return (while
/// `module_annual` is on), every month ("Por mes", newest first, with its
/// changed marker and record links), then the informational disclaimers.
///
/// Every figure is a History server field, shown as sent (§6). Coming back
/// from a month, the year is read again and the month's new state is
/// announced, as on the old list.
class CobaltoAnualView extends ConsumerStatefulWidget {
  /// Shows [year]; [onReturn] reads it again after a month or one of its
  /// record lists was opened.
  const new({required this.year, required this.onReturn, super.key});

  /// The year shown.
  final HistoryYear year;

  /// Called when the user comes back from a month or a record list.
  final VoidCallback onReturn;

  @override
  ConsumerState<CobaltoAnualView> createState() => _CobaltoAnualViewState();
}

class _CobaltoAnualViewState extends ConsumerState<CobaltoAnualView>
    with HistoryMonthOpener<CobaltoAnualView> {
  HistoryYear get year => widget.year;

  @override
  HistoryYear get shownYear => widget.year;

  @override
  VoidCallback get readYearAgain => widget.onReturn;

  @override
  void didUpdateWidget(CobaltoAnualView oldWidget) {
    super.didUpdateWidget(oldWidget);
    announceReturnOnNewYear(oldWidget.year);
  }

  void _openMonth(String period) =>
      openFromYear(TaxEngineRoutes.estimateOf(period), announcing: period);

  @override
  Widget build(BuildContext context) {
    final hasAnnual = ref.useFlag(AppModule.annual);
    final declaration = hasAnnual
        ? _DeclarationCard(
            key: const ValueKey('anual-declaration'),
            fiscalYear: year.fiscalYear,
          )
        : null;
    final blocks = isHistoryYearEmpty(year)
        ? [
            HistoryEmpty(onOpen: openFromYear),
            EstimateLegend(text: year.legend),
            ?declaration,
          ]
        : _blocks(declaration);
    // Each block is its own screen-reader stop.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.sm,
      children: [
        for (final block in blocks) Semantics(container: true, child: block),
      ],
    );
  }

  List<Widget> _blocks(Widget? declaration) {
    final l10n = AppLocalizations.of(context);
    final notes = year.disclaimers.where(
      (d) =>
          d.severity == DisclaimerSeverity.info ||
          d.severity == DisclaimerSeverity.$unknown,
    );
    final months = year.months;
    return [
      for (final (index, disclaimer) in _bySeverity(
        DisclaimerSeverity.strong,
      ).indexed)
        CpaReviewBanner(
          key: index == 0 ? const ValueKey('history-cpa-banner') : null,
          disclaimer: disclaimer,
        ),
      CobaltoMonthBars(
        key: const ValueKey('anual-chart'),
        year: year,
        onOpen: _openMonth,
      ),
      _YearTotal(
        key: const ValueKey('anual-year-total'),
        totals: year.yearTotals,
      ),
      EstimateLegend(text: year.legend),
      for (final disclaimer in _bySeverity(DisclaimerSeverity.warning))
        DisclaimerWarning(disclaimer: disclaimer),
      ?declaration,
      CobaltoSectionCard(
        title: l10n.cobaltoAnnualMonths,
        children: [
          for (final month in months)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: HistoryMonthTile(
                key: ValueKey('history-month-${month.period}'),
                month: month,
                isDivided: false,
                onOpen: () => _openMonth(month.period),
                onOpenRecords: openFromYear,
              ),
            ),
        ],
      ),
      for (final disclaimer in notes) DisclaimerNote(disclaimer: disclaimer),
    ];
  }

  Iterable<Disclaimer> _bySeverity(DisclaimerSeverity severity) =>
      year.disclaimers.where((d) => d.severity == severity);
}

/// "Impuestos del año": the server's sum of the monthly estimates, its ISR
/// and IVA, withholdings when any, and that it is not the annual return.
class _YearTotal extends StatelessWidget {
  const new({required this.totals, super.key});

  final HistoryYearTotals totals;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final muted = text.bodyMedium?.copyWith(color: tokens.colors.muted);
    final withholdings = totals.withholdingsToRemitCents;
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
          spacing: AppSpacing.xxs,
          children: [
            Text(l10n.cobaltoAnnualYearTaxes, style: muted),
            Text(
              formatMoney(totals.totalPayableRoundedCents),
              style: text.titleLarge?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              l10n.historyTaxLine(
                formatMoney(totals.isrPayableRoundedCents),
                formatMoney(totals.ivaPayableRoundedCents),
              ),
              style: muted,
            ),
            if (withholdings > 0)
              Text(
                l10n.historyWithholdings(formatMoney(withholdings)),
                style: muted,
              ),
            Text(l10n.cobaltoAnnualYearTaxesNote, style: muted),
          ],
        ),
      ),
    );
  }
}

/// "Declaración anual": opens the annual estimate, which is available any
/// time (plan §6); the chip says when it is filed.
class _DeclarationCard extends StatelessWidget {
  const new({required this.fiscalYear, super.key});

  final int fiscalYear;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final text = Theme.of(context).textTheme;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radii.card),
        side: BorderSide(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => unawaited(context.push<void>(AnnualRoutes.estimate)),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpacing.sm,
            children: [
              Container(
                width: _iconTile,
                height: _iconTile,
                decoration: BoxDecoration(
                  color: colors.legendBg,
                  borderRadius: BorderRadius.circular(tokens.radii.control),
                ),
                child: Icon(Icons.description_outlined, color: colors.primary),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpacing.xxs,
                  children: [
                    Text(l10n.annualTitle, style: text.titleMedium),
                    Text(
                      l10n.cobaltoAnnualDeclarationBody('$fiscalYear'),
                      style: text.bodyMedium?.copyWith(color: colors.muted),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.bg,
                        border: Border.all(color: colors.border),
                        borderRadius: BorderRadius.circular(
                          tokens.radii.control,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xs,
                          vertical: AppSpacing.xxs,
                        ),
                        child: Text(
                          l10n.cobaltoAnnualDeclarationChip,
                          style: text.labelMedium,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: colors.muted),
            ],
          ),
        ),
      ),
    );
  }
}
