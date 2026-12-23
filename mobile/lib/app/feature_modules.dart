import 'package:cuentla/core/access/plans_location.dart';
import 'package:cuentla/core/flags/app_module.dart';
import 'package:cuentla/core/flags/flags_provider.dart';
import 'package:cuentla/core/router/feature_module.dart';
import 'package:cuentla/core/session/sign_out_steps.dart';
import 'package:cuentla/features/annual/annual_routes.dart';
import 'package:cuentla/features/auth/auth_routes.dart';
import 'package:cuentla/features/expenses/expenses_routes.dart';
import 'package:cuentla/features/history/application/history_view_marker.dart';
import 'package:cuentla/features/history/history_routes.dart';
import 'package:cuentla/features/incomes/incomes_routes.dart';
import 'package:cuentla/features/reminders/application/push_device.dart';
import 'package:cuentla/features/reminders/reminders_routes.dart';
import 'package:cuentla/features/subscriptions/subscriptions_routes.dart';
import 'package:cuentla/features/tax_engine/application/estimate_rendered.dart';
import 'package:cuentla/features/tax_engine/tax_engine_routes.dart';
import 'package:cuentla/features/taxpayers/taxpayers_routes.dart';
import 'package:flutter_riverpod/misc.dart';

/// Every module slice this build ships, composed at the app root so `core/`
/// never imports a feature. The router lets the user reach only the enabled
/// ones (`featureModulesProvider`).
final List<FeatureModule> appFeatureModules = [
  authFeature,
  taxpayersFeature,
  incomesFeature,
  expensesFeature,
  taxEngineFeature,
  historyFeature,
  remindersFeature,
  annualFeature,
  subscriptionsFeature,
];

/// How the slices talk without importing each other, wired at the app
/// root: an estimate shown tells History, which marks the month viewed
/// (M8, only while `module_history` is on); signing out first removes this
/// device's push registration (M9-09, only while `module_reminders` is on;
/// a no-op when never registered), and a registration that may survive
/// that (a failed delete, or the module OFF) goes with the session on the
/// server (`logout`'s `device_id`, M9 security gate F1); the paywall's
/// "Ver planes" opens the subscriptions slice's Planes (M7-5.4, only while
/// `module_subscriptions` is on).
final List<Override> appFeatureWiring = [
  plansLocationProvider.overrideWithValue(SubscriptionsRoutes.plans),
  estimateRenderedListenerProvider.overrideWith(
    (ref) => HistoryViewMarker(ref).onEstimateRendered,
  ),
  signOutStepsProvider.overrideWith(
    (ref) => [
      () async {
        if (!ref.read(moduleEnabledProvider(AppModule.reminders))) return;
        await ref.read(pushDeviceProvider).unregister();
      },
    ],
  ),
  signOutDeviceIdProvider.overrideWith(
    (ref) =>
        () => ref.read(pushDeviceProvider).registeredId(),
  ),
];
