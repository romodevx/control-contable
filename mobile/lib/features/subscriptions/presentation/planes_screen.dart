import 'dart:async';

import 'package:control_contable/api/generated/models/access_level.dart';
import 'package:control_contable/api/generated/models/access_summary.dart';
import 'package:control_contable/core/access/read_only_access.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/core/purchases/purchases_gateway.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/text_weight.dart';
import 'package:control_contable/features/auth/application/legal_documents.dart';
import 'package:control_contable/features/auth/application/profile.dart';
import 'package:control_contable/features/auth/presentation/legal_document_link.dart';
import 'package:control_contable/features/subscriptions/application/plans_offering.dart';
import 'package:control_contable/features/subscriptions/application/purchase_controller.dart';
import 'package:control_contable/features/subscriptions/domain/plan_pricing.dart';
import 'package:control_contable/features/subscriptions/presentation/manage_subscription_link.dart';
import 'package:control_contable/features/subscriptions/presentation/plan_card.dart';
import 'package:control_contable/features/subscriptions/presentation/purchase_feedback.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The Planes screen (M7-5.2, `docs/design/cobalto/Planes.dc.html`): the
/// store's current offering as radio cards (yearly preselected, savings
/// computed from the store prices), what a plan includes, the
/// store-required renewal terms for the selected plan, links to the terms
/// and the privacy notice, *Suscribirme* and *Restaurar compras*
/// (App Store 3.1.2, Google Play subscriptions policy; M7-AC8).
///
/// The access shown (the header chip, the intro) is the server's
/// (`GET /v1/me`), never the store's.
class PlanesScreen extends ConsumerStatefulWidget {
  /// Creates the screen.
  const new({super.key});

  @override
  ConsumerState<PlanesScreen> createState() => _PlanesScreenState();
}

class _PlanesScreenState extends ConsumerState<PlanesScreen> {
  /// The chosen product; `null` until the person picks one (the
  /// preselected plan then).
  String? _chosen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final offering = ref.watch(plansOfferingProvider);
    final flow = ref.watch(purchaseControllerProvider);
    listenToPurchaseFlow(context, ref);
    final plans = orderedPlans(offering.value?.packages ?? const []);
    final selected =
        plans.where((plan) => plan.productId == _chosen).firstOrNull ??
        preselectedPlan(plans);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const _Header(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.md,
                  AppSpacing.md,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppSpacing.md,
                  children: [
                    const _Intro(),
                    switch (offering) {
                      AsyncData() when plans.isEmpty => _Message(
                        l10n.plansEmpty,
                      ),
                      AsyncData() => _PlanList(
                        plans: plans,
                        selected: selected,
                        onSelect: (plan) =>
                            setState(() => _chosen = plan.productId),
                      ),
                      AsyncError(:final error) => _LoadFailure(error: error),
                      _ => const _Loading(),
                    },
                    if (PurchaseStepNotice.shows(flow))
                      PurchaseStepNotice(flow: flow),
                    const _Perks(),
                    if (selected != null) _Terms(plan: selected),
                    const _LegalLinks(),
                  ],
                ),
              ),
            ),
            if (!offering.isLoading) _Actions(selected: selected, flow: flow),
          ],
        ),
      ),
    );
  }
}

/// The access chip and the close control.
class _Header extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final colors = context.tokens.colors;
    final chip = ref.watch(readOnlyAccessProvider)
        ? l10n.plansChipTrialEnded
        : _chipText(ref.watch(profileProvider).value?.access, l10n);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.xs,
        AppSpacing.sm,
        0,
      ),
      child: Row(
        spacing: AppSpacing.xs,
        children: [
          Icon(Icons.timer_outlined, color: colors.primary),
          Expanded(
            child: Text(
              chip ?? '',
              style: Theme.of(context).textTheme.bodySmall
                  ?.weighted(FontWeight.w600, context.tokens.typography),
            ),
          ),
          IconButton(
            tooltip: l10n.cobaltoClose,
            onPressed: () => Navigator.of(context).maybePop(),
            constraints: const BoxConstraints.tightFor(
              width: AppSizes.cobaltoMinTarget,
              height: AppSizes.cobaltoMinTarget,
            ),
            style: IconButton.styleFrom(
              foregroundColor: colors.text,
              backgroundColor: colors.surface,
              side: BorderSide(color: colors.border),
              shape: const CircleBorder(),
            ),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }

  static String? _chipText(AccessSummary? access, AppLocalizations l10n) =>
      switch (access?.access) {
        AccessLevel.trial => switch (access?.trialDaysLeft) {
          final days? => l10n.plansChipTrialDays(days),
          null => l10n.cobaltoPlanTrial,
        },
        AccessLevel.readOnly => l10n.plansChipTrialEnded,
        AccessLevel.pro => l10n.cobaltoPlanPro,
        AccessLevel.comp => l10n.cobaltoPlanComp,
        AccessLevel.$unknown || null => null,
      };
}

/// The title and what a plan changes for this person.
class _Intro extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final level = ref.watch(readOnlyAccessProvider)
        ? AccessLevel.readOnly
        : ref.watch(profileProvider).value?.access.access;
    final intro = switch (level) {
      AccessLevel.readOnly => l10n.plansIntroReadOnly,
      AccessLevel.pro || AccessLevel.comp => l10n.plansIntroActive,
      _ => l10n.plansIntroTrial,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.xs,
        children: [
          Semantics(
            header: true,
            child: Text(
              l10n.plansHeadline,
              style: text.headlineMedium?.weighted(
                FontWeight.w800,
                tokens.typography,
              ),
            ),
          ),
          Text(
            intro,
            style: text.bodyMedium?.copyWith(color: tokens.colors.muted),
          ),
        ],
      ),
    );
  }
}

/// The radio group of the plans.
class _PlanList extends StatelessWidget {
  const new({
    required this.plans,
    required this.selected,
    required this.onSelect,
  });

  final List<PlanOffer> plans;
  final PlanOffer? selected;
  final ValueChanged<PlanOffer> onSelect;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: AppLocalizations.of(context).plansGroupLabel,
    explicitChildNodes: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.sm,
      children: [
        for (final plan in plans)
          PlanCard(
            key: ValueKey('plan-${plan.productId}'),
            offer: plan,
            plans: plans,
            selected: plan == selected,
            onSelect: () => onSelect(plan),
          ),
      ],
    ),
  );
}

/// The offering is on its way.
class _Loading extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpacing.xl),
    child: Center(
      child: CircularProgressIndicator(
        semanticsLabel: AppLocalizations.of(context).plansLoading,
      ),
    ),
  );
}

/// The offering could not be read: offline or another failure, and a retry.
class _LoadFailure extends ConsumerWidget {
  const new({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final offline = switch (error) {
      PurchasesException(reason: PurchaseFailure.network) => true,
      ApiUnreachable() => true,
      _ => false,
    };
    return _Message(
      offline ? l10n.plansOffline : l10n.plansLoadFailed,
      action: OutlinedButton(
        onPressed: () => ref.invalidate(plansOfferingProvider),
        child: Text(l10n.plansRetry),
      ),
    );
  }
}

/// A message in place of the plans (empty, offline, failure).
class _Message extends StatelessWidget {
  const new(this.message, {this.action});

  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.colors.surface,
        border: Border.all(color: tokens.colors.border),
        borderRadius: BorderRadius.circular(tokens.radii.card),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpacing.sm,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            ?action,
          ],
        ),
      ),
    );
  }
}

/// What a plan includes (copy only; AI quotas from ADR-0016).
class _Perks extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final perks = [
      (l10n.plansPerkRecordsTitle, l10n.plansPerkRecordsBody),
      (l10n.plansPerkEstimateTitle, l10n.plansPerkEstimateBody),
      (l10n.plansPerkAiTitle, l10n.plansPerkAiBody),
      (l10n.plansPerkRemindersTitle, l10n.plansPerkRemindersBody),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.xs,
        children: [
          Semantics(
            header: true,
            child: Text(
              l10n.plansPerksTitle,
              style: text.bodySmall?.weighted(
                FontWeight.w600,
                tokens.typography,
              ),
            ),
          ),
          for (final (title, body) in perks)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpacing.sm,
              children: [
                Icon(Icons.check, color: tokens.colors.primary),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: title,
                          style: text.bodyMedium?.weighted(
                            FontWeight.w600,
                            tokens.typography,
                          ),
                        ),
                        TextSpan(
                          text: ' $body',
                          style: text.bodyMedium?.copyWith(
                            color: tokens.colors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The store-required renewal terms of [plan] for this device's store
/// (PLAN-subscriptions §7): price and period from the store package.
class _Terms extends ConsumerWidget {
  const new({required this.plan});

  final PlanOffer plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final period = switch (plan.period) {
      PlanPeriod.weekly => l10n.plansPeriodWeek,
      PlanPeriod.monthly => l10n.plansPeriodMonth,
      PlanPeriod.yearly => l10n.plansPeriodYear,
    };
    final terms = switch (ref.watch(storePlatformProvider)) {
      StorePlatform.appStore => l10n.plansLegalAppStore(
        plan.priceString,
        period,
      ),
      StorePlatform.playStore => l10n.plansLegalPlayStore(
        plan.priceString,
        period,
      ),
    };
    return Text(
      terms,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodySmall,
    );
  }
}

/// Términos y condiciones · Aviso de privacidad, at their current versions
/// (store review asks for both next to the purchase). The app has no static
/// copy of their URLs, so while they load a progress shows, and if they
/// fail a retry; *Suscribirme* stays off until they show ([_Actions]).
class _LegalLinks extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return switch (ref.watch(legalDocumentsProvider)) {
      AsyncData(value: final documents) => Wrap(
        alignment: WrapAlignment.center,
        children: [
          LegalDocumentLink(label: l10n.plansTerms, document: documents.terms),
          LegalDocumentLink(
            label: l10n.plansPrivacy,
            document: documents.privacyNotice,
          ),
        ],
      ),
      AsyncError() => _Message(
        l10n.plansLegalFailed,
        action: OutlinedButton(
          onPressed: () => ref.invalidate(legalDocumentsProvider),
          child: Text(l10n.plansRetry),
        ),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}

/// *Suscribirme* (with a plan to buy) and *Restaurar compras*; a store
/// plan gets *Administrar suscripción* instead of *Suscribirme*, granted
/// access (`comp`) nothing to buy. *Suscribirme* needs the legal links on
/// screen; neither action starts over a running, pending or unsynced
/// purchase (the notice's *Reintentar* is the way on then).
class _Actions extends ConsumerWidget {
  const new({required this.selected, required this.flow});

  final PlanOffer? selected;
  final PurchaseFlow flow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final controller = ref.read(purchaseControllerProvider.notifier);
    final level = ref.watch(readOnlyAccessProvider)
        ? AccessLevel.readOnly
        : ref.watch(profileProvider).value?.access.access;
    final linksShown = ref.watch(legalDocumentsProvider).hasValue;
    final plan = selected;
    final canStart = flow.canStart;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.xs,
        AppSpacing.xl,
        AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.xxs,
        children: [
          if (level == AccessLevel.pro)
            FilledButton(
              onPressed: () =>
                  unawaited(openSubscriptionManagement(context, ref)),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(AppSizes.control),
              ),
              child: Text(l10n.cobaltoSettingsManage),
            )
          else if (plan != null && level != AccessLevel.comp)
            FilledButton(
              onPressed: canStart && linksShown
                  ? () => unawaited(controller.purchase(plan))
                  : null,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(AppSizes.control),
              ),
              child: flow.busy
                  ? SizedBox.square(
                      dimension: AppSpacing.xl,
                      child: CircularProgressIndicator(
                        semanticsLabel: l10n.plansBusy,
                      ),
                    )
                  : Text(l10n.plansSubscribe),
            ),
          TextButton(
            onPressed: canStart ? () => unawaited(controller.restore()) : null,
            child: Text(l10n.plansRestore),
          ),
        ],
      ),
    );
  }
}
