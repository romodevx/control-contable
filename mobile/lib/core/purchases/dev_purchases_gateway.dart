import 'package:control_contable/core/config/app_config.dart';
import 'package:control_contable/core/purchases/fake_purchases_gateway.dart';
import 'package:control_contable/core/purchases/purchases_gateway.dart';
import 'package:control_contable/core/purchases/rcfake_purchases_gateway.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

/// `--dart-define=RCFAKE_URL=http://localhost:8081`: in dev only, a
/// purchase is also recorded in `cmd/rcfake`, so the local API's sync
/// grants `pro` end to end.
const String _rcfakeUrl = String.fromEnvironment('RCFAKE_URL');

/// The `cmd/rcfake` root the dev gateway drives; empty for none.
final rcfakeUrlProvider = Provider<String>(
  (ref) => _rcfakeUrl,
  name: 'rcfakeUrlProvider',
);

/// The dev entrypoint's store wiring: the in-memory fake, driving
/// `cmd/rcfake` when [rcfakeUrlProvider] names it. Only `main_dev.dart`
/// imports this file, so staging and prod builds never compile the fakes
/// in (M7 epic gate m3); a non-dev flavor still gets no store.
final List<Override> devPurchasesOverrides = [
  purchasesGatewayProvider.overrideWith(_devGateway),
];

PurchasesGateway _devGateway(Ref ref) {
  if (ref.watch(appConfigProvider).flavor != AppFlavor.dev) {
    return const UnavailablePurchasesGateway();
  }
  final store = FakePurchasesGateway();
  final rcfake = ref.watch(rcfakeUrlProvider);
  if (rcfake.isEmpty) return store;
  final dio = Dio(BaseOptions(baseUrl: rcfake));
  ref.onDispose(dio.close);
  return RcFakePurchasesGateway(
    store: store,
    dio: dio,
    platform: ref.watch(storePlatformProvider),
    now: DateTime.now,
  );
}
