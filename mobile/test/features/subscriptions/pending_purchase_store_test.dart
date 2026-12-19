import 'package:control_contable/features/subscriptions/data/pending_purchase_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  late PreferencesPendingPurchaseStore store;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    store = PreferencesPendingPurchaseStore(SharedPreferencesAsync());
  });

  test('keeps, reads back and forgets a purchase', () async {
    await store.write((userId: 'user-a', syncKey: 'key-1'));
    expect(await store.read(), (userId: 'user-a', syncKey: 'key-1'));

    await store.write((userId: 'user-a', syncKey: null));
    expect(await store.read(), (userId: 'user-a', syncKey: null));

    await store.clear();
    expect(await store.read(), isNull);
  });

  test('a corrupt value reads as none', () async {
    await SharedPreferencesAsync().setString(pendingPurchaseKey, '{nope');
    expect(await store.read(), isNull);

    await SharedPreferencesAsync().setString(pendingPurchaseKey, '[1]');
    expect(await store.read(), isNull);
  });
}
