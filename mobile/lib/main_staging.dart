import 'package:cuentla/app/bootstrap.dart';
import 'package:cuentla/core/config/app_config.dart';

/// Staging flavor: needs --dart-define=API_BASE_URL=https://...
Future<void> main() => bootstrap(AppFlavor.staging);
