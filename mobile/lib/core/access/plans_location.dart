import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The Planes location (M7-5.4), wired at the app root by the
/// subscriptions slice so `core/` never imports it; `null` in a build
/// without Planes. Entry points show only while `module_subscriptions` is
/// on (the route is unreachable otherwise).
final plansLocationProvider = Provider<String?>(
  (ref) => null,
  name: 'plansLocationProvider',
);
