import 'dart:async';

import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/features/subscriptions/application/purchase_controller.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Tells each finished purchase or restore of [purchaseControllerProvider]
/// in a snack bar, announced too (VoiceOver reads no snack bar), and
/// announces a flow that turns pending or whose sync failed (their notices
/// stay on the screen). A confirmed plan also closes Planes (the snack bar
/// stays over the screen below). Call from the screen's `build`.
void listenToPurchaseFlow(BuildContext context, WidgetRef ref) =>
    ref.listen<PurchaseFlow>(purchaseControllerProvider, (previous, next) {
      final l10n = AppLocalizations.of(context);
      final notice = next.notice;
      if (notice != null && next.serial != previous?.serial) {
        final message = purchaseNoticeText(notice, l10n);
        _announce(context, message);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(message)));
        if (notice == PurchaseNotice.activated ||
            notice == PurchaseNotice.restored) {
          Navigator.of(context).maybePop();
        }
        return;
      }
      if (next.step == previous?.step) return;
      switch (next.step) {
        case PurchaseStep.pending:
          _announce(context, l10n.plansPurchasePending);
        case PurchaseStep.syncFailed:
          _announce(context, l10n.plansSyncFailed);
        case PurchaseStep.idle || PurchaseStep.inStore || PurchaseStep.syncing:
          break;
      }
    });

void _announce(BuildContext context, String message) => unawaited(
  SemanticsService.sendAnnouncement(
    View.of(context),
    message,
    Directionality.of(context),
  ),
);

/// The words of [notice].
String purchaseNoticeText(PurchaseNotice notice, AppLocalizations l10n) =>
    switch (notice) {
      PurchaseNotice.activated => l10n.plansActivated,
      PurchaseNotice.restored => l10n.plansRestored,
      PurchaseNotice.nothingToRestore => l10n.plansNothingToRestore,
      PurchaseNotice.cancelled => l10n.plansPurchaseCancelled,
      PurchaseNotice.storeOffline => l10n.plansPurchaseFailedNetwork,
      PurchaseNotice.notAllowed => l10n.plansPurchaseNotAllowed,
      PurchaseNotice.storeUnavailable => l10n.plansStoreUnavailable,
      PurchaseNotice.failed => l10n.plansPurchaseFailed,
    };

/// The flow's persistent notice on Planes, if its step has one: a pending
/// purchase (Ask to Buy, a slow card, a charge our server does not show
/// yet), or a charge whose sync failed, with *Reintentar* (same key).
class PurchaseStepNotice extends ConsumerWidget {
  /// The notice of [flow].
  const new({required this.flow, super.key});

  /// The current flow.
  final PurchaseFlow flow;

  /// Whether [flow]'s step has a notice.
  static bool shows(PurchaseFlow flow) =>
      flow.step == PurchaseStep.pending || flow.step == PurchaseStep.syncFailed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final (icon, message) = switch (flow.step) {
      PurchaseStep.pending => (Icons.hourglass_top, l10n.plansPurchasePending),
      PurchaseStep.syncFailed => (Icons.sync_problem, l10n.plansSyncFailed),
      PurchaseStep.idle ||
      PurchaseStep.inStore ||
      PurchaseStep.syncing => (null, null),
    };
    if (icon == null || message == null) return const SizedBox.shrink();
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.colors.legendBg,
        borderRadius: BorderRadius.circular(tokens.radii.card),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpacing.sm,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpacing.sm,
              children: [
                Icon(icon, color: tokens.colors.legendText),
                Expanded(
                  child: Text(
                    message,
                    style: text.bodyMedium?.copyWith(
                      color: tokens.colors.legendText,
                    ),
                  ),
                ),
              ],
            ),
            if (flow.step == PurchaseStep.syncFailed)
              OutlinedButton(
                onPressed: () => unawaited(
                  ref.read(purchaseControllerProvider.notifier).retrySync(),
                ),
                child: Text(l10n.plansRetry),
              ),
          ],
        ),
      ),
    );
  }
}
