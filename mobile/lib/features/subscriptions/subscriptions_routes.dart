import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/router/feature_module.dart';
import 'package:control_contable/features/subscriptions/presentation/planes_screen.dart';
import 'package:go_router/go_router.dart';

/// Locations owned by `module_subscriptions`.
abstract final class SubscriptionsRoutes {
  /// The Planes screen (M7-5.2): the store's plans, purchase and restore.
  static const plans = '/planes';
}

/// The Subscriptions slice: unreachable while `module_subscriptions` is off
/// (the server's `404` is the security boundary), and, like every slice,
/// while signed out (the paywall is never shown to an anonymous user).
final FeatureModule subscriptionsFeature = FeatureModule(
  module: AppModule.subscriptions,
  routes: [
    GoRoute(
      path: SubscriptionsRoutes.plans,
      builder: (context, state) => const PlanesScreen(),
    ),
  ],
);
