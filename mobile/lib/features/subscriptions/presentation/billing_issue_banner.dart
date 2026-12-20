import 'dart:async';

import 'package:control_contable/api/generated/models/subscription_state.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/features/subscriptions/application/subscription_status.dart';
import 'package:control_contable/features/subscriptions/presentation/manage_subscription_link.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Plan states in which the store is retrying a failed renewal.
const Set<SubscriptionState> _billingIssues = {
  SubscriptionState.gracePeriod,
  SubscriptionState.billingRetry,
};

/// Inicio's billing-issue banner (PLAN-subscriptions, Should): while the
/// store retries a failed renewal, asks the user to update the payment
/// method in the store, with *Administrar suscripción*. Nothing while
/// `module_subscriptions` is off (the status is not even read), while the
/// status loads or fails, or for any other plan state.
class BillingIssueBanner extends ConsumerWidget {
  /// Creates the banner, followed by [bottomSpacing] when it shows.
  const new({this.bottomSpacing = 0, super.key});

  /// Space under the banner when it shows (none when it does not).
  final double bottomSpacing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.useFlag(AppModule.subscriptions)) return const SizedBox.shrink();
    final state = ref.watch(subscriptionStatusProvider).value?.plan?.state;
    if (!_billingIssues.contains(state)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final banner = Semantics(
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.colors.surface,
          border: Border.all(color: tokens.colors.error),
          borderRadius: BorderRadius.circular(tokens.radii.card),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpacing.xs,
            children: [
              Text(
                l10n.billingIssueBanner,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              TextButton(
                onPressed: () =>
                    unawaited(openSubscriptionManagement(context, ref)),
                child: Text(l10n.cobaltoSettingsManage),
              ),
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: bottomSpacing),
      child: banner,
    );
  }
}
