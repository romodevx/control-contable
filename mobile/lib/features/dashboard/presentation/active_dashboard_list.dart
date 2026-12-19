import 'package:control_contable/api/generated/models/dashboard.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/features/dashboard/application/dashboard.dart';
import 'package:control_contable/features/dashboard/presentation/dashboard_states.dart';
import 'package:control_contable/features/taxpayers/application/active_taxpayer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Builds a home's blocks, in reading order, for a loaded [dashboard];
/// [reload] reads it again.
typedef DashboardBlocks = List<Widget> Function(
  Dashboard dashboard,
  VoidCallback reload,
);

/// The body every home shares (Home M6 and Cobalto Inicio RD-3): pull to
/// refresh over [leading] and the dashboard of the active taxpayer, with
/// one set of load rules (MODULE-dashboard §5):
///
/// - the taxpayer or the dashboard loading: [DashboardSkeleton], never the
///   previous taxpayer's figures;
/// - no active taxpayer: [DashboardNoTaxpayer];
/// - a failed read, even a refresh over loaded figures: [DashboardFailure]
///   with a retry (no cached figures);
/// - loaded: the [blocks], each its own screen-reader container, spaced by
///   [blockSpacing].
class ActiveDashboardList extends ConsumerWidget {
  /// The list of [leading] widgets, then the dashboard's [blocks].
  const new({
    required this.leading,
    required this.blocks,
    required this.blockSpacing,
    required this.padding,
    super.key,
  });

  /// What comes before the dashboard (header, onboarding launcher).
  final List<Widget> leading;

  /// The loaded dashboard's blocks.
  final DashboardBlocks blocks;

  /// Space between the loaded blocks.
  final double blockSpacing;

  /// The list's padding.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final taxpayer = ref.watch(activeTaxpayerProvider);
    final taxpayerId = taxpayer.value?.id;
    return RefreshIndicator(
      onRefresh: () => _refresh(ref, taxpayerId),
      child: ListView(
        padding: padding,
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          ...leading,
          if (taxpayerId != null)
            _DashboardContent(
              taxpayerId: taxpayerId,
              blocks: blocks,
              spacing: blockSpacing,
            )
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
      // The provider holds the failure; the list shows it with a retry.
    }
  }
}

class _DashboardContent extends ConsumerWidget {
  const new({
    required this.taxpayerId,
    required this.blocks,
    required this.spacing,
  });

  final String taxpayerId;
  final DashboardBlocks blocks;
  final double spacing;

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
        spacing: spacing,
        children: [
          for (final block in blocks(loaded, reload))
            Semantics(container: true, child: block),
        ],
      );
    }
    return const DashboardSkeleton();
  }
}
