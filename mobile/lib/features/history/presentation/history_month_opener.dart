import 'dart:async';

import 'package:control_contable/api/generated/models/history_year.dart';
import 'package:control_contable/features/history/presentation/history_month_labels.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// How a view of a History year opens what hangs from it (a month's
/// estimate, one of its record lists) and comes back: the year is read
/// again (US-H2) and the state of the month returned from ("Visto …") is
/// announced politely once the re-read arrives (MODULE-history §6).
///
/// Shared by the old list and the Cobalto Anual tab; the state calls
/// [announceReturnOnNewYear] from `didUpdateWidget`.
mixin HistoryMonthOpener<T extends StatefulWidget> on State<T> {
  /// The month just returned from, announced when its re-read arrives.
  String? _returnedFrom;

  /// The year shown.
  HistoryYear get shownYear;

  /// Reads the year again.
  VoidCallback get readYearAgain;

  /// Announces the month returned from when [previous] is not the year
  /// shown now (the re-read arrived).
  void announceReturnOnNewYear(HistoryYear previous) {
    if (identical(previous, shownYear)) return;
    final period = _returnedFrom;
    _returnedFrom = null;
    if (period == null) return;
    final month = shownYear.months.where((m) => m.period == period).firstOrNull;
    if (month == null) return;
    final state = HistoryMonthLabels(context, month).returnState;
    if (state == null) return;
    final view = View.of(context);
    final direction = Directionality.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        // Polite by default: it never interrupts.
        SemanticsService.sendAnnouncement(view, state, direction),
      );
    });
  }

  /// Opens [location] (a month's estimate, M5-25, whose regimes lead to
  /// the breakdown, M5-26; or one of its record lists), then reads the
  /// year again and, for a month ([announcing]), announces its new state.
  void openFromYear(String location, {String? announcing}) => unawaited(
    context.push<void>(location).whenComplete(() {
      if (!mounted) return;
      _returnedFrom = announcing;
      readYearAgain();
    }),
  );
}
