import 'package:cuentla/api/generated/models/annual_computed_section_kind.dart';
import 'package:cuentla/core/router/back_navigation.dart';
import 'package:cuentla/core/theme/app_spacing.dart';
import 'package:cuentla/core/widgets/cobalto/page_header.dart';
import 'package:cuentla/core/widgets/cobalto/redesign_switch.dart';
import 'package:cuentla/core/widgets/load_status.dart';
import 'package:cuentla/features/annual/annual_routes.dart';
import 'package:cuentla/features/annual/application/annual_estimate.dart';
import 'package:cuentla/features/annual/presentation/annual_breakdown_view.dart';
import 'package:cuentla/features/annual/presentation/annual_states.dart';
import 'package:cuentla/features/annual/presentation/cobalto/cobalto_annual_breakdown_view.dart';
import 'package:cuentla/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One annual section's computation (ANN-18): every step with its amount,
/// source and legal basis. Read from the server on every visit; the client
/// never recomputes.
///
/// With `module_redesign_cobalto` on (PLAN-redesign-cobalto RD-8.2) the
/// same provider, states and retry sit under a Cobalto header, the steps
/// drawn by [CobaltoAnnualBreakdownView].
class AnnualBreakdownScreen extends ConsumerWidget {
  /// The breakdown of [section] in [fiscalYear] for [taxpayerId].
  const new({
    required this.taxpayerId,
    required this.fiscalYear,
    required this.section,
    super.key,
  });

  /// Whose breakdown.
  final String taxpayerId;

  /// The fiscal year.
  final int fiscalYear;

  /// The computed section.
  final AnnualComputedSectionKind section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final query = (
      taxpayerId: taxpayerId,
      fiscalYear: fiscalYear,
      section: section,
    );
    final breakdown = ref.watch(annualBreakdownProvider(query));
    final isCobalto = watchRedesign(ref);
    final list = ListView(
      padding: const EdgeInsets.all(AppSpacing.gutter),
      children: [
        if (breakdown.value case final loaded? when isCobalto)
          CobaltoAnnualBreakdownView(breakdown: loaded)
        else if (breakdown.value case final loaded?)
          AnnualBreakdownView(breakdown: loaded)
        else if (breakdown.error case final error?)
          AnnualFailure(
            error: error,
            onRetry: () => ref.invalidate(annualBreakdownProvider(query)),
          )
        else
          LoadStatus(message: l10n.annualBreakdownLoading, busy: true),
      ],
    );
    if (!isCobalto) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.annualBreakdownTitle)),
        body: list,
      );
    }
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            CobaltoPageHeader(
              title: l10n.annualBreakdownTitle,
              subtitle: l10n.cobaltoAnnualDetailTitle('$fiscalYear'),
              action: CobaltoHeaderAction.back,
              onAction: () => popOrGo(context, fallback: AnnualRoutes.estimate),
            ),
            Expanded(child: list),
          ],
        ),
      ),
    );
  }
}
