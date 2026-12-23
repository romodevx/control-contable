import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kontla/core/flags/app_module.dart';
import 'package:kontla/core/flags/flags_repository.dart';
import 'package:kontla/core/router/app_router.dart';
import 'package:kontla/core/widgets/kontla_mark.dart';
import 'package:kontla/features/auth/application/pending_sign_up.dart';
import 'package:kontla/features/auth/auth_routes.dart';
import 'package:kontla/features/auth/presentation/consents_section.dart';
import 'package:kontla/features/auth/presentation/login_screen.dart';

import '../../helpers/cobalto_a11y.dart';
import '../../helpers/synthetic_password.dart';
import 'pump_auth.dart';

const Set<AppModule> _cobalto = {AppModule.redesignCobalto};
const _email = 'Correo electrónico';
const _password = 'Contraseña';
const _missing = 'Escribe este dato.';
const _notAccepted = 'Marca esta casilla para continuar.';

/// RD-10.1: Login, Registro and VerificarCorreo in the Cobalto look
/// (PLAN-redesign-cobalto), the same forms and rules underneath.
void main() {
  late AuthHarness harness;

  setUp(() => harness = AuthHarness());

  Future<void> open(
    WidgetTester tester, {
    String? location,
    bool redesign = true,
    Brightness brightness = Brightness.light,
  }) => harness.pump(
    tester,
    location: location,
    brightness: brightness,
    alsoEnabled: redesign ? _cobalto : const {},
  );

  Future<void> openVerify(
    WidgetTester tester, {
    bool redesign = true,
    Brightness brightness = Brightness.light,
  }) async {
    await open(tester, redesign: redesign, brightness: brightness);
    harness.container
        .read(pendingSignUpProvider.notifier)
        .start(
          SignUpDraft(
            email: 'ana@example.mx',
            password: syntheticPassword(),
            name: 'Ana',
          ),
        );
    harness.container.read(appRouterProvider).go(AuthRoutes.verifyEmail);
    await tester.pumpAndSettle();
  }

  Future<void> tapButton(WidgetTester tester, String label) async {
    final button = find.widgetWithText(FilledButton, label);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  group('Login (RD-10.1)', () {
    testWidgets('flag ON: brand, heading and the same two fields, no app '
        'bar, no social sign-in', (tester) async {
      await open(tester);

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(AppBar), findsNothing);
      // The brand is the K mark (owner, 2026-12-23), read out as "Kontla".
      expect(find.byType(KontlaMark), findsOneWidget);
      expect(find.text('Kontla'), findsNothing);
      expect(find.bySemanticsLabel('Kontla'), findsOneWidget);
      expect(find.text('Entra a tu cuenta'), findsOneWidget);
      expect(find.text('Tu información viaja cifrada'), findsOneWidget);
      expect(inputLabeled(_email), findsOneWidget);
      expect(inputLabeled(_password), findsOneWidget);
      expect(find.textContaining('Google'), findsNothing);
      expect(find.textContaining('Apple'), findsNothing);
      expect(find.textContaining('Olvidaste'), findsNothing);
    });

    testWidgets('flag OFF: the old screen under its app bar', (tester) async {
      await open(tester, redesign: false);

      expect(find.widgetWithText(AppBar, 'Iniciar sesión'), findsOneWidget);
      expect(find.text('Entra a tu cuenta'), findsNothing);
    });

    testWidgets('flag ON: empty fields still ask for both, nothing sent', (
      tester,
    ) async {
      await open(tester);

      await tapButton(tester, 'Entrar');

      expect(find.text('$_email: $_missing'), findsOneWidget);
      expect(find.text('$_password: $_missing'), findsOneWidget);
      expect(harness.repository.logins, isEmpty);
    });

    testWidgets('flag ON: valid credentials sign in', (tester) async {
      await open(tester);
      await tester.enterText(inputLabeled(_email), 'ana@example.mx');
      await tester.enterText(inputLabeled(_password), syntheticPassword());

      await tapButton(tester, 'Entrar');

      expect(harness.repository.logins.single.email, 'ana@example.mx');
      expect(harness.tokens.token, 'refresh');
    });

    testWidgets('flag ON: "Crear cuenta" opens the Cobalto sign-up', (
      tester,
    ) async {
      await open(tester);

      final link = find.widgetWithText(TextButton, 'Crear cuenta');
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pumpAndSettle();

      expect(find.text('Crea tu cuenta'), findsOneWidget);
    });

    testWidgets('signed out, the flags come from the public endpoint: the '
        'login waits on the splash for them and never flashes the old '
        'look', (tester) async {
      final answer = Completer<Set<AppModule>>();
      await harness.pump(
        tester,
        flagsRepository: _Pending(answer.future),
        settle: false,
      );

      expect(find.byType(LoginScreen), findsNothing);
      expect(find.text('Iniciar sesión'), findsNothing);

      answer.complete({AppModule.auth, AppModule.redesignCobalto});
      await tester.pumpAndSettle();

      expect(find.text('Entra a tu cuenta'), findsOneWidget);
      expect(find.byType(AppBar), findsNothing);
    });
  });

  group('Registro (RD-10.1)', () {
    testWidgets('flag ON: Cobalto header with a back control; flag OFF: '
        'the app bar', (tester) async {
      await open(tester, location: AuthRoutes.register);

      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Crea tu cuenta'), findsOneWidget);
      expect(find.bySemanticsLabel('Regresar'), findsOneWidget);
    });

    testWidgets('flag OFF: the old screen', (tester) async {
      await open(tester, location: AuthRoutes.register, redesign: false);

      expect(find.widgetWithText(AppBar, 'Crear cuenta'), findsOneWidget);
      expect(find.text('Crea tu cuenta'), findsNothing);
    });

    testWidgets('the consents read exactly the same in both looks', (
      tester,
    ) async {
      await open(tester, location: AuthRoutes.register, redesign: false);
      final legacy = _textsUnder(tester, find.byType(ConsentsSection));

      harness = AuthHarness();
      await open(tester, location: AuthRoutes.register);
      final cobalto = _textsUnder(tester, find.byType(ConsentsSection));

      expect(cobalto, legacy);
      expect(
        cobalto,
        containsAll(<String>[
          'Acepto el aviso de privacidad',
          'Acepto los términos y condiciones',
        ]),
      );
    });

    testWidgets('flag ON: both consents stay required; the request carries '
        'the document versions', (tester) async {
      await open(tester, location: AuthRoutes.register);

      await tapButton(tester, 'Crear cuenta');
      expect(find.text(_notAccepted), findsNWidgets(2));
      expect(harness.repository.registered, isEmpty);

      await tester.enterText(inputLabeled(_email), 'ana@example.mx');
      await tester.enterText(inputLabeled(_password), syntheticPassword());
      for (final consent in [
        'Acepto el aviso de privacidad',
        'Acepto los términos y condiciones',
      ]) {
        await tester.ensureVisible(find.text(consent));
        await tester.tap(find.text(consent));
        await tester.pump();
      }
      await tapButton(tester, 'Crear cuenta');

      final sent = harness.repository.registered.single;
      expect(sent.acceptedDocuments, hasLength(2));
      expect(find.text('Confirma tu correo'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Regresar'));
      await tester.pumpAndSettle();

      expect(find.text('Crea tu cuenta'), findsOneWidget);
      expect(
        harness.container.read(pendingSignUpProvider),
        isNull,
        reason: 'leaving the code step forgets the draft, password included',
      );
    });

    testWidgets('flag ON: the back control returns to the login', (
      tester,
    ) async {
      await open(tester);
      final link = find.widgetWithText(TextButton, 'Crear cuenta');
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('Regresar'));
      await tester.pumpAndSettle();

      expect(find.text('Entra a tu cuenta'), findsOneWidget);
    });
  });

  group('Registro dirty path (RD-11.1 decision)', () {
    testWidgets('flag ON: back with typed data returns to the login without '
        'asking, as the old screen does: nothing is saved yet and the '
        'password must not linger', (tester) async {
      await open(tester);
      final link = find.widgetWithText(TextButton, 'Crear cuenta');
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pumpAndSettle();
      final email = inputLabeled(_email);
      await tester.ensureVisible(email);
      await tester.enterText(email, 'ana@example.mx');
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('Regresar'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Entra a tu cuenta'), findsOneWidget);
      expect(harness.repository.registered, isEmpty);
    });
  });

  group('VerificarCorreo (RD-10.1)', () {
    testWidgets('flag ON: Cobalto header, where the code went, the code '
        'field and the resend countdown', (tester) async {
      await openVerify(tester);

      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Confirma tu correo'), findsOneWidget);
      expect(find.textContaining('ana@example.mx'), findsOneWidget);
      expect(inputLabeled('Código de verificación'), findsOneWidget);
      expect(find.textContaining('Otro código disponible en'), findsOneWidget);

      await harness.elapse(tester, const Duration(seconds: 60));
      expect(find.text('Enviar otro código'), findsOneWidget);
    });

    testWidgets('flag OFF: the old screen', (tester) async {
      await openVerify(tester, redesign: false);

      expect(find.widgetWithText(AppBar, 'Confirmar correo'), findsOneWidget);
      expect(find.text('Confirma tu correo'), findsNothing);
    });

    testWidgets('flag ON: the resend action waits, sends a new code and '
        'waits again', (tester) async {
      await openVerify(tester);
      const resend = 'Enviar otro código';
      expect(find.text(resend), findsNothing);

      await harness.elapse(tester, const Duration(seconds: 60));
      await tester.ensureVisible(find.text(resend));
      await tester.tap(find.text(resend));
      await tester.pumpAndSettle();

      expect(harness.repository.resent, ['ana@example.mx']);
      expect(
        find.text(
          'Si hay un registro pendiente con ese correo, enviamos un código '
          'nuevo.',
        ),
        findsOneWidget,
      );
      expect(find.text('Otro código disponible en 1:00.'), findsOneWidget);
      await harness.elapse(tester, const Duration(seconds: 60));
    });

    testWidgets('flag ON: a missing code is still asked for', (tester) async {
      await openVerify(tester);

      await tapButton(tester, 'Confirmar');

      expect(find.text('Código de verificación: $_missing'), findsOneWidget);
      expect(harness.repository.verified, isEmpty);
    });
  });

  group('a11y and text scaling (flag ON)', () {
    final screens = <String, Future<void> Function(WidgetTester, Brightness)>{
      'login': (tester, brightness) => open(tester, brightness: brightness),
      'register': (tester, brightness) =>
          open(tester, location: AuthRoutes.register, brightness: brightness),
      'verify': (tester, brightness) =>
          openVerify(tester, brightness: brightness),
    };
    for (final MapEntry(key: name, value: openScreen) in screens.entries) {
      for (final brightness in Brightness.values) {
        testWidgets('$name meets the tap-target, label and contrast '
            'guidelines (${brightness.name})', (tester) async {
          final semantics = tester.ensureSemantics();
          await openScreen(tester, brightness);

          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          semantics.dispose();
        });
      }
      for (final scale in [1.3, 2.0]) {
        testWidgets('$name has no overflow at text ×$scale', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await openScreen(tester, Brightness.light);

          expect(tester.takeException(), isNull);
        });
      }
      for (final brightness in Brightness.values) {
        testWidgets('$name at text ×$cobaltoSweepScale (${brightness.name}) '
            'meets the guidelines', (tester) async {
          final semantics = tester.ensureSemantics();
          tester.platformDispatcher.textScaleFactorTestValue =
              cobaltoSweepScale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await openScreen(tester, brightness);

          expect(tester.takeException(), isNull);
          await expectCobaltoGuidelines(tester);
          semantics.dispose();
        });
      }
    }
  });
}

/// Every text drawn under [root], in order.
List<String> _textsUnder(WidgetTester tester, Finder root) => [
  for (final widget in tester.widgetList<Text>(
    find.descendant(of: root, matching: find.byType(Text)),
  ))
    widget.data ?? widget.textSpan?.toPlainText() ?? '',
];

/// A flags source whose first answer arrives when [answer] completes.
class _Pending implements FlagsRepository {
  new(this.answer);

  final Future<Set<AppModule>> answer;

  @override
  Future<Set<AppModule>> fetchEnabled() => answer;
}
