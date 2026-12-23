import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kontla/core/router/boot_splash_screen.dart';
import 'package:kontla/core/widgets/kontla_mark.dart';
import 'package:kontla/l10n/app_localizations.dart';

void main() {
  testWidgets('the boot splash is the animated K, announced as loading', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('es'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: BootSplashScreen(),
      ),
    );

    expect(find.byType(KontlaMarkLoader), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    final label = AppLocalizations.of(
      tester.element(find.byType(BootSplashScreen)),
    ).bootLoading;
    expect(find.bySemanticsLabel(label), findsOneWidget);
  });

  testWidgets('under reduced motion the splash shows the still K', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('es'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: BootSplashScreen(),
        ),
      ),
    );

    expect(tester.hasRunningAnimations, isFalse);
    expect(find.byType(KontlaMark), findsOneWidget);
  });
}
