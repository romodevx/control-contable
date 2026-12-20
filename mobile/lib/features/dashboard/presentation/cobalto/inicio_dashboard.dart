import 'package:control_contable/api/generated/models/access_level.dart';
import 'package:control_contable/api/generated/models/dashboard.dart';
import 'package:control_contable/api/generated/models/taxpayer_estimate_status.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flag_gate.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/features/dashboard/domain/dashboard_trend.dart';
import 'package:control_contable/features/dashboard/presentation/access_banner.dart';
import 'package:control_contable/features/dashboard/presentation/active_dashboard_list.dart';
import 'package:control_contable/features/dashboard/presentation/cobalto/inicio_empty.dart';
import 'package:control_contable/features/dashboard/presentation/cobalto/inicio_hero.dart';
import 'package:control_contable/features/dashboard/presentation/cobalto/inicio_quick_actions.dart';
import 'package:control_contable/features/dashboard/presentation/cobalto/inicio_this_month_slot.dart';
import 'package:control_contable/features/subscriptions/presentation/billing_issue_banner.dart';
import 'package:control_contable/features/taxpayers/presentation/no_regime_prompt.dart';
import 'package:control_contable/features/taxpayers/presentation/onboarding_launcher.dart';
import 'package:flutter/material.dart';

/// Cobalto Inicio's body (PLAN-redesign-cobalto RD-3): pull to refresh
/// over [header] and the dashboard of the active taxpayer. The same
/// providers, load states and rules as `DashboardHome`; only the look and
/// the order follow the artboard. The trend lives on Anual (ADR-0018).
/// Place it behind `FlagGate(module: AppModule.dashboard, …)`.
class InicioDashboard extends StatelessWidget {
  /// Inicio under [header].
  const new({required this.header, super.key});

  /// The taxpayer switcher (RD-3.2), first in reading order.
  final Widget header;

  @override
  Widget build(BuildContext context) => ActiveDashboardList(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.gutter,
      AppSpacing.sm,
      AppSpacing.gutter,
      AppSpacing.xl,
    ),
    blockSpacing: AppSpacing.md,
    leading: [
      header,
      const FlagGate(module: AppModule.taxpayers, child: OnboardingLauncher()),
      const SizedBox(height: AppSpacing.sm),
      // A store retrying a failed renewal (M7): nothing otherwise.
      const BillingIssueBanner(bottomSpacing: AppSpacing.md),
    ],
    blocks: _blocks,
  );

  /// Inicio in reading order (artboard Inicio, §8.3): access banner →
  /// strong CPA banner + hero + legend → quick actions → "Este mes" (the
  /// IVA equation and its legend, RD-3.4).
  static List<Widget> _blocks(Dashboard dashboard, VoidCallback reload) {
    final status = heroStatusOf(dashboard);
    final estimate = dashboard.estimate;
    final legend = dashboard.legend ?? estimate?.legend;
    final month = dashboard.month;
    return [
      if (dashboard.access.access
          case AccessLevel.trial || AccessLevel.readOnly)
        AccessBanner(access: dashboard.access),
      if (dashboard.isEmpty)
        const InicioEmpty()
      else if (estimate != null && status == TaxpayerEstimateStatus.none)
        const FlagGate(module: AppModule.taxpayers, child: NoRegimePrompt())
      // The estimate always carries its legend (contract), so the hero is
      // never dropped for a missing dashboard-level one.
      else if (estimate != null)
        InicioHero(
          estimate: estimate,
          status: status,
          legend: legend ?? estimate.legend,
        ),
      InicioQuickActions(
        readOnly: dashboard.access.access == AccessLevel.readOnly,
        onReturn: reload,
      ),
      if (!dashboard.isEmpty &&
          (month.incomeCents != null || month.expenseCents != null))
        InicioThisMonthSlot(
          month: month,
          estimate: estimate,
          status: status,
          legend: legend,
        ),
    ];
  }
}
