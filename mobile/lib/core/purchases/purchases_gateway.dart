import 'package:control_contable/core/config/app_config.dart';
import 'package:control_contable/core/purchases/fake_purchases_gateway.dart';
import 'package:control_contable/core/purchases/plan_offer.dart';
import 'package:control_contable/core/purchases/rcfake_purchases_gateway.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The store SDK, behind a port (ADR-0019 D12): the UI, the purchase flow
/// and their tests run on [FakePurchasesGateway] until the owner approves
/// `purchases_flutter`, whose adapter (M7-5.5) is then the only file that
/// imports it.
///
/// The SDK lists packages and runs the store sheet; it never decides
/// access: the app reads that from the server after a sync (T12). It is
/// configured with our user id after sign-in and never left anonymous, so
/// every method but [configure] and [logIn] needs a configured user.
abstract interface class PurchasesGateway {
  /// Starts the SDK for [appUserId] (our user UUID).
  Future<void> configure({required String appUserId});

  /// Switches the SDK to [appUserId] (another account signed in).
  Future<void> logIn(String appUserId);

  /// The current offering; `null` when the store offers nothing. Throws a
  /// [PurchasesException] when the store cannot be read.
  Future<PlanOffering?> currentOffering();

  /// Opens the store sheet for [offer].
  Future<PurchaseOutcome> purchase(PlanOffer offer);

  /// Restores the store account's purchases (Restaurar compras).
  Future<PurchaseOutcome> restore();
}

/// The gateway of a build without a store SDK (staging and prod until
/// M7-5.5): no offering, every purchase refused. The flag stays OFF there
/// until then; this keeps a premature flip harmless.
class UnavailablePurchasesGateway implements PurchasesGateway {
  /// The gateway.
  const new();

  static const PurchaseOutcome _refused = PurchaseFailed(
    PurchaseFailure.storeUnavailable,
  );

  @override
  Future<void> configure({required String appUserId}) async {}

  @override
  Future<void> logIn(String appUserId) async {}

  @override
  Future<PlanOffering?> currentOffering() async => null;

  @override
  Future<PurchaseOutcome> purchase(PlanOffer offer) async => _refused;

  @override
  Future<PurchaseOutcome> restore() async => _refused;
}

/// `--dart-define=RCFAKE_URL=http://localhost:8081`: in dev only, a
/// purchase is also recorded in `cmd/rcfake`, so the local API's sync
/// grants `pro` end to end.
const String _rcfakeUrl = String.fromEnvironment('RCFAKE_URL');

/// The `cmd/rcfake` root the dev gateway drives; empty for none. Read only
/// by the dev flavor.
final rcfakeUrlProvider = Provider<String>(
  (ref) => _rcfakeUrl,
  name: 'rcfakeUrlProvider',
);

/// The device's store: the App Store on Apple platforms, Google Play
/// otherwise. Tests override it.
final storePlatformProvider = Provider<StorePlatform>(
  (ref) => switch (defaultTargetPlatform) {
    TargetPlatform.iOS || TargetPlatform.macOS => StorePlatform.appStore,
    _ => StorePlatform.playStore,
  },
  name: 'storePlatformProvider',
);

/// The app's store gateway: the in-memory fake in dev (driving `cmd/rcfake`
/// when [rcfakeUrlProvider] names it), no store elsewhere until the SDK
/// adapter lands (M7-5.5). Tests override it with a [FakePurchasesGateway].
final purchasesGatewayProvider = Provider<PurchasesGateway>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.flavor != AppFlavor.dev) {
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
}, name: 'purchasesGatewayProvider');
