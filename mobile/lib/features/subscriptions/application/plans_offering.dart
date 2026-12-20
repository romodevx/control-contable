import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/core/purchases/purchases_gateway.dart';
import 'package:control_contable/core/purchases/purchases_identity.dart';
import 'package:control_contable/features/auth/application/profile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The store's current offering for the signed-in user: the SDK is pointed
/// at the user's id first (never anonymous, ADR-0019 D12). `null` when the
/// store offers nothing. Fails with a `PurchasesException` (the store) or
/// an `ApiFailure` (the profile); the screen offers a retry.
final FutureProvider<PlanOffering?> plansOfferingProvider =
    FutureProvider.autoDispose<PlanOffering?>(
      (ref) async {
        // Only the id: a refreshed profile (after a purchase) keeps the list.
        final userId = await ref.watch(
          profileProvider.selectAsync((me) => me.id),
        );
        await ref.read(purchasesIdentityProvider).ensureUser(userId);
        return await ref.read(purchasesGatewayProvider).currentOffering();
      },
      name: 'plansOfferingProvider',
      retry: _noAutomaticRetry,
    );

Duration? _noAutomaticRetry(int retryCount, Object error) => null;
