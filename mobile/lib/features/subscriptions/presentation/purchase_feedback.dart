import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/features/subscriptions/application/purchase_controller.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Tells each finished purchase or restore of [purchaseControllerProvider]
/// in a snack bar; an activated plan also closes Planes (the snack bar
/// stays over the screen below). Call from the screen's `build`.
void listenToPurchaseFlow(BuildContext context, WidgetRef ref) =>
    ref.listen<PurchaseFlow>(purchaseControllerProvider, (previous, next) {
      final notice = next.notice;
      if (notice == null || next.serial == previous?.serial) return;
      final message = purchaseNoticeText(notice, AppLocalizations.of(context));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
      if (notice == PurchaseNotice.activated) {
        Navigator.of(context).maybePop();
      }
    });

/// The words of [notice].
String purchaseNoticeText(PurchaseNotice notice, AppLocalizations l10n) =>
    switch (notice) {
      PurchaseNotice.activated => l10n.plansActivated,
      PurchaseNotice.cancelled => l10n.plansPurchaseCancelled,
      PurchaseNotice.storeOffline => l10n.plansPurchaseFailedNetwork,
      PurchaseNotice.notAllowed => l10n.plansPurchaseNotAllowed,
      PurchaseNotice.storeUnavailable => l10n.plansStoreUnavailable,
      PurchaseNotice.failed => l10n.plansPurchaseFailed,
    };

/// The store accepted a purchase it has not charged yet (Ask to Buy, a
/// slow card): the plan activates when it does. Persistent while pending.
class PurchasePendingNotice extends StatelessWidget {
  /// The notice of [flow].
  const new({required this.flow, super.key});

  /// The pending flow.
  final PurchaseFlow flow;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.colors.legendBg,
          borderRadius: BorderRadius.circular(tokens.radii.card),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpacing.sm,
            children: [
              Icon(Icons.hourglass_top, color: tokens.colors.legendText),
              Expanded(
                child: Text(
                  AppLocalizations.of(context).plansPurchasePending,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: tokens.colors.legendText),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
