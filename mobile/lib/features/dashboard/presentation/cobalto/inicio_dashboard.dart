import 'package:control_contable/api/generated/models/access_level.dart';
import 'package:control_contable/api/generated/models/dashboard.dart';
import 'package:control_contable/api/generated/models/taxpayer_estimate_status.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flag_gate.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/features/dashboard/application/dashboard.dart';
import 'package:control_contable/features/dashboard/domain/dashboard_trend.dart';
import 'package:control_contable/features/dashboard/presentation/access_banner.dart';
import 'package:control_contable/features/dashboard/presentation/cobalto/inicio_empty.dart';
import 'package:control_contable/features/dashboard/presentation/cobalto/inicio_hero.dart';
import 'package:control_contable/features/dashboard/presentation/cobalto/inicio_quick_actions.dart';
import 'package:control_contable/features/dashboard/presentation/cobalto/inicio_this_month_slot.dart';
import 'package:control_contable/features/dashboard/presentation/dashboard_states.dart';
import 'package:control_contable/features/taxpayers/application/active_taxpayer.dart';
import 'package:control_contable/features/taxpayers/presentation/no_regime_prompt.dart';
import 'package:control_contable/features/taxpayers/presentation/onboarding_launcher.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Cobalto Inicio's body (PLAN-redesign-cobalto RD-3): pull to refresh
/// over [header] and the dashboard of the active taxpayer. The same
/// providers, load states and rules as `DashboardHome`; only the look and
/// the order follow the artboard. The trend lives on Anual (ADR-0018).
/// Place it behind `FlagGate(module: AppModule.dashboard, …)`.
class InicioDashboard extends ConsumerWidget {
  /// Inicio under [header].
  const new({required this.header, super.key});

  /// The taxpayer switcher (RD-3.2), first in reading order.
  final Widget header;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final taxpayer = ref.watch(activeTaxpayerProvider);
    final taxpayerId = taxpayer.value?.id;
    return RefreshIndicator(
      onRefresh: () => _refresh(ref, taxpayerId),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          AppSpacing.sm,
          AppSpacing.gutter,
          AppSpacing.xl,
        ),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          header,
          const FlagGate(
            module: AppModule.taxpayers,
            child: OnboardingLauncher(),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (taxpayerId != null)
            _InicioContent(taxpayerId: taxpayerId)
          else if (taxpayer.isLoading)
            const DashboardSkeleton()
          else
            const DashboardNoTaxpayer(),
        ],
      ),
    );
  }

  static Future<void> _refresh(WidgetRef ref, String? taxpayerId) async {
    if (taxpayerId == null) return;
    try {
      final reloaded = ref.refresh(dashboardProvider(taxpayerId).future);
      await reloaded;
    } on ApiFailure {
      // The provider holds the failure; Inicio shows it with a retry.
    }
  }
}

class _InicioContent extends ConsumerWidget {
  const new({required this.taxpayerId});

  final String taxpayerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(dashboardProvider(taxpayerId));
    void reload() => ref.invalidate(dashboardProvider(taxpayerId));
    // A failed read wins over the previous value: no cached figures
    // (MODULE-dashboard §5), so a failed refresh is the error state.
    if (dashboard.error case final error? when !dashboard.isLoading) {
      return DashboardFailure(error: error, onRetry: reload);
    }
    if (dashboard.value case final loaded?) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.md,
        children: [
          for (final block in _blocks(loaded, reload))
            Semantics(container: true, child: block),
        ],
      );
    }
    return const DashboardSkeleton();
  }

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
      else if (estimate != null && legend != null)
        InicioHero(estimate: estimate, status: status, legend: legend),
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
