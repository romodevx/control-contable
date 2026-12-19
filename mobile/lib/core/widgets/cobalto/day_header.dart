import 'package:control_contable/core/widgets/cobalto/section_card.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// The heading over one day of movements: "Hoy", "Ayer", otherwise the
/// es-MX short date ("5 dic"), with the year when it is not [today]'s
/// (PLAN-redesign-cobalto RD-1.3, Movimientos artboard).
///
/// [today] is passed in (read it from `clockProvider`) so the widget stays
/// pure and deterministic. Only the calendar day of both dates counts.
class CobaltoDayHeader extends StatelessWidget {
  /// A heading for [day], relative to [today].
  const new({required this.day, required this.today, super.key});

  /// The day the movements below belong to.
  final DateTime day;

  /// The current day.
  final DateTime today;

  @override
  Widget build(BuildContext context) => CobaltoSectionHeading(_label(context));

  String _label(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final material = MaterialLocalizations.of(context);
    final date = DateUtils.dateOnly(day);
    final current = DateUtils.dateOnly(today);
    // Calendar arithmetic (not a 24 h subtraction): DST-safe.
    final yesterday = DateTime(current.year, current.month, current.day - 1);
    if (date == current) return l10n.cobaltoDayToday;
    if (date == yesterday) return l10n.cobaltoDayYesterday;
    final monthDay = material.formatShortMonthDay(date);
    return date.year == current.year ? monthDay : '$monthDay ${date.year}';
  }
}
