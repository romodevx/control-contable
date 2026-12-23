import 'package:kontla/app/bootstrap.dart';
import 'package:kontla/core/config/app_config.dart';

/// Prod (store) flavor: needs --dart-define=API_BASE_URL=https://...
Future<void> main() => bootstrap(AppFlavor.prod);
