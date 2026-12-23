import 'package:cuentla/app/bootstrap.dart';
import 'package:cuentla/core/config/app_config.dart';
import 'package:cuentla/core/purchases/dev_purchases_gateway.dart';

/// Dev flavor: local API (port 3000), or the Prism mock with USE_MOCK=true.
/// The only entrypoint that wires the in-memory store (and cmd/rcfake).
Future<void> main() =>
    bootstrap(AppFlavor.dev, overrides: devPurchasesOverrides);
