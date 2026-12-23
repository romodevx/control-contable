import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kontla/core/router/app_router.dart';
import 'package:kontla/core/session/forget_toasts_on_sign_out.dart';
import 'package:kontla/core/session/session.dart';
import 'package:kontla/core/theme/app_theme.dart';
import 'package:kontla/core/theme/design_direction.dart';
import 'package:kontla/features/reminders/presentation/reminder_push_listener.dart';
import 'package:kontla/l10n/app_localizations.dart';

/// The app's only locale.
const appLocale = Locale('es', 'MX');

/// Root widget: router, light/dark theme from the active design direction,
/// es-MX localization. Follows the system brightness.
class KontlaApp extends ConsumerWidget {
  /// Creates the root widget.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final direction = ref.watch(designDirectionProvider);
    final session = ref.watch(sessionProvider);
    return MaterialApp.router(
      builder: (context, child) => ForgetToastsOnSignOut(
        session: session,
        child: ReminderPushListener(child: child ?? const SizedBox.shrink()),
      ),
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(direction.light, Brightness.light),
      darkTheme: buildAppTheme(direction.dark, Brightness.dark),
      locale: appLocale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      routerConfig: router,
    );
  }
}
