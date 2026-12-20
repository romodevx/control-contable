import 'package:control_contable/core/purchases/plan_offer.dart';

/// Where the App Store lists the account's subscriptions.
final Uri _appStoreSubscriptions = Uri.parse(
  'https://apps.apple.com/account/subscriptions',
);

/// Where Google Play lists the account's subscriptions. Its `sku` and
/// `package` deep link needs the app's package name, which this build does
/// not read; the list is one tap away from it.
final Uri _playStoreSubscriptions = Uri.parse(
  'https://play.google.com/store/account/subscriptions',
);

/// Where "Administrar suscripción" goes (PLAN-subscriptions §7): the
/// server's [managementUrl] when it is an https page, else [store]'s
/// subscriptions page. Anything else the server could carry (`http:`,
/// `javascript:`, an intent) is never opened.
Uri manageSubscriptionUrl({
  required String? managementUrl,
  required StorePlatform store,
}) {
  final url = managementUrl == null ? null : Uri.tryParse(managementUrl);
  if (url != null && url.isScheme('https') && url.host.isNotEmpty) return url;
  return switch (store) {
    StorePlatform.appStore => _appStoreSubscriptions,
    StorePlatform.playStore => _playStoreSubscriptions,
  };
}
