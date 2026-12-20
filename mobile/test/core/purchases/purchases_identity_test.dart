import 'package:control_contable/core/purchases/fake_purchases_gateway.dart';
import 'package:control_contable/core/purchases/purchases_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('configures once with the user id, then logs in on a switch', () async {
    final gateway = FakePurchasesGateway();
    final identity = PurchasesIdentity(gateway);

    await identity.ensureUser('user-a');
    await identity.ensureUser('user-a');
    await identity.ensureUser('user-b');

    expect(gateway.calls, ['configure:user-a', 'logIn:user-b']);
    expect(gateway.appUserId, 'user-b');
  });

  test('an empty id is refused: the store never sees an anonymous user', () {
    final identity = PurchasesIdentity(FakePurchasesGateway());

    expect(() => identity.ensureUser(''), throwsArgumentError);
  });
}
