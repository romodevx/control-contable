import 'package:control_contable/api/generated/models/dashboard_month.dart';
import 'package:control_contable/features/dashboard/presentation/month_card.dart';
import 'package:flutter/material.dart';

/// Where Cobalto Inicio's "Este mes" goes (PLAN-redesign-cobalto RD-3.4):
/// IVA cobrado, IVA pagado and the worked equation, with the legend under
/// it. RD-3.4 needs the taxpayer-level `totals.iva_components` (RD-3.1,
/// §6), so until it lands the slot keeps the month's income and expense
/// card ([MonthCard]) and computes nothing.
class InicioThisMonthSlot extends StatelessWidget {
  /// The slot for [month].
  const new({required this.month, super.key});

  /// This month's figures, from the server.
  final DashboardMonth month;

  @override
  Widget build(BuildContext context) => MonthCard(month: month);
}
