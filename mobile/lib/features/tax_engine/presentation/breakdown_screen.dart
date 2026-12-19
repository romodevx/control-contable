import 'dart:async';

import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/widgets/cobalto/page_header.dart';
import 'package:control_contable/core/widgets/cobalto/redesign_switch.dart';
import 'package:control_contable/core/widgets/load_status.dart';
import 'package:control_contable/features/tax_engine/application/breakdown.dart';
import 'package:control_contable/features/tax_engine/domain/estimate_periods.dart';
import 'package:control_contable/features/tax_engine/presentation/breakdown_view.dart';
import 'package:control_contable/features/tax_engine/presentation/cobalto/cobalto_breakdown_view.dart';
import 'package:control_contable/features/tax_engine/presentation/estimate_states.dart';
import 'package:control_contable/features/tax_engine/tax_engine_routes.dart';
import 'package:control_contable/features/taxpayers/domain/periods.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// One regime's breakdown for a month (M5-26): every step of the
/// computation with its amount, source and legal basis. Read from the
/// server on every visit; the client never recomputes.
///
/// With `module_redesign_cobalto` on it is Cobalto "Cómo se calcula"
/// (PLAN-redesign-cobalto RD-7.1): the same provider, states and retry
/// under a header naming the month and regime, with "Tus datos" to the
/// regime's inputs, the breakdown drawn by [CobaltoBreakdownView].
class BreakdownScreen extends ConsumerWidget {
  /// The breakdown of [regime] in [period] for [taxpayerId].
  const new({
    required this.taxpayerId,
    required this.period,
    required this.regime,
    super.key,
  });

  /// Whose breakdown.
  final String taxpayerId;

  /// The month (`YYYY-MM`).
  final String period;

  /// The regime code.
  final String regime;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final query = (taxpayerId: taxpayerId, period: period, regime: regime);
    final breakdown = ref.watch(breakdownProvider(query));
    final isCobalto = watchRedesign(ref);
    final list = ListView(
      padding: const EdgeInsets.all(AppSpacing.gutter),
      children: [
        if (breakdown.value case final loaded? when isCobalto)
          CobaltoBreakdownView(breakdown: loaded)
        else if (breakdown.value case final loaded?)
          BreakdownView(breakdown: loaded)
        else if (breakdown.error case final error?)
          EstimateFailure(
            error: error,
            onRetry: () => ref.invalidate(breakdownProvider(query)),
          )
        else
          LoadStatus(message: l10n.breakdownLoading, busy: true),
      ],
    );
    if (!isCobalto) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.breakdownTitle)),
        body: list,
      );
    }
    final month = MaterialLocalizations.of(context)
        .formatMonthYear(periodMonth(period));
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            CobaltoPageHeader(
              title: l10n.cobaltoEstimateTitle,
              subtitle: l10n.cobaltoBreakdownSubtitle(month, regime),
              action: CobaltoHeaderAction.back,
              onAction: () => _back(context),
              trailing: TextButton(
                onPressed: () => unawaited(
                  context.push<void>(
                    TaxEngineRoutes.taxInputs(
                      taxpayerId,
                      regime,
                      fiscalYear: fiscalYearOf(period),
                    ),
                  ),
                ),
                child: Text(l10n.cobaltoEstimateInputs),
              ),
            ),
            Expanded(child: list),
          ],
        ),
      ),
    );
  }

  /// Back to the estimate; the estimate itself when the breakdown is the
  /// first page (a deep link).
  static void _back(BuildContext context) {
    if (context.canPop()) {
      context.pop();
      return;
    }
    context.go(TaxEngineRoutes.estimate);
  }
}
