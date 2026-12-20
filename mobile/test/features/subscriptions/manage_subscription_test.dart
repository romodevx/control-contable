import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/features/subscriptions/domain/manage_subscription.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the server management_url when it is https', () {
    expect(
      manageSubscriptionUrl(
        managementUrl: 'https://apps.apple.com/account/subscriptions?x=1',
        store: StorePlatform.appStore,
      ),
      Uri.parse('https://apps.apple.com/account/subscriptions?x=1'),
    );
  });

  final refused = {
    'none': null,
    'http': 'http://example.com/manage',
    'javascript': 'javascript:alert(1)',
    'no host': 'https:///path',
    'unparseable': 'https://[::1',
  };
  for (final MapEntry(key: name, value: url) in refused.entries) {
    test('$name: the store fallback', () {
      expect(
        manageSubscriptionUrl(
          managementUrl: url,
          store: StorePlatform.playStore,
        ),
        Uri.parse('https://play.google.com/store/account/subscriptions'),
      );
      expect(
        manageSubscriptionUrl(
          managementUrl: url,
          store: StorePlatform.appStore,
        ),
        Uri.parse('https://apps.apple.com/account/subscriptions'),
      );
    });
  }
}
