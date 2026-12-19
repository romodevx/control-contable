import 'package:control_contable/api/generated/models/subscription_store.dart';
import 'package:control_contable/core/links/url_opener.dart';
import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/core/purchases/purchases_gateway.dart';
import 'package:control_contable/features/subscriptions/application/subscription_status.dart';
import 'package:control_contable/features/subscriptions/domain/manage_subscription.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Opens where the user manages their store subscription: the server's
/// `management_url` when it is https, else the store page of the plan's
/// store (or of this device when the status cannot be read). A snack bar
/// says so when nothing could be opened.
Future<void> openSubscriptionManagement(
  BuildContext context,
  WidgetRef ref,
) async {
  final failed = AppLocalizations.of(context).cobaltoSettingsManageFailed;
  final messenger = ScaffoldMessenger.of(context);
  final device = ref.read(storePlatformProvider);
  final opener = ref.read(urlOpenerProvider);
  final plan = await ref
      .read(subscriptionStatusProvider.future)
      .then((status) => status.plan, onError: (Object _) => null);
  final store = switch (plan?.store) {
    SubscriptionStore.appStore => StorePlatform.appStore,
    SubscriptionStore.playStore => StorePlatform.playStore,
    SubscriptionStore.$unknown || null => null,
  };
  final url = manageSubscriptionUrl(
    managementUrl: plan?.managementUrl,
    store: store ?? device,
  );
  if (!await opener(url)) {
    messenger.showSnackBar(SnackBar(content: Text(failed)));
  }
}
