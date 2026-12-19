import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/features/auth/auth_routes.dart';
import 'package:control_contable/features/auth/presentation/goodbye_screen.dart';
import 'package:control_contable/features/auth/presentation/profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/synthetic_password.dart';
import 'pump_auth.dart';

const _title = 'Mi cuenta';
const _name = 'Nombre';
const _save = 'Guardar cambios';
const _discardTitle = '¿Descartar los cambios?';
const _keep = 'Seguir editando';
const _discard = 'Descartar';
const _deleteEntry = 'Eliminar mi cuenta';
const _password = 'Contraseña actual';
const _confirm = 'Eliminar cuenta';
const _cancel = 'Cancelar';

void main() {
  late AuthHarness harness;

  setUp(() => harness = AuthHarness());

  Future<void> openProfile(WidgetTester tester, {bool redesign = true}) =>
      harness.pump(
        tester,
        signedIn: true,
        alsoEnabled: {if (redesign) AppModule.redesignCobalto},
        location: AuthRoutes.profile,
      );

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Future<void> tapBack(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('Regresar'));
    await tester.pumpAndSettle();
  }

  Future<void> typeName(WidgetTester tester, String name) async {
    await tester.enterText(inputLabeled(_name), name);
    await tester.pumpAndSettle();
  }

  group('Perfil (RD-9.2), flag ON', () {
    testWidgets('a Cobalto header, the initials and the two cards', (
      tester,
    ) async {
      await openProfile(tester);

      expect(find.byType(AppBar), findsNothing);
      expect(find.text(_title), findsOneWidget);
      expect(find.text('AG'), findsOneWidget);
      expect(find.text('Tus datos'), findsOneWidget);
      expect(find.text('Seguridad y datos'), findsOneWidget);
      expect(find.text('ana@example.mx'), findsOneWidget);
      expect(find.text(_deleteEntry), findsOneWidget);
      // Cut from the artboard (§7): no endpoints.
      expect(find.text('Cambiar contraseña'), findsNothing);
      expect(find.text('Exportar mis datos'), findsNothing);
    });

    testWidgets('back without changes leaves at once', (tester) async {
      await openProfile(tester);

      await tapBack(tester);

      expect(find.byType(ProfileScreen), findsNothing);
      expect(find.text(_discardTitle), findsNothing);
    });

    testWidgets('header back with an unsaved name asks; keep stays', (
      tester,
    ) async {
      await openProfile(tester);
      await typeName(tester, 'Ana María');

      await tapBack(tester);
      expect(find.text(_discardTitle), findsOneWidget);
      await tapText(tester, _keep);

      expect(find.byType(ProfileScreen), findsOneWidget);
      expect(find.text('Ana María'), findsOneWidget);
    });

    testWidgets('header back with an unsaved name, discard leaves', (
      tester,
    ) async {
      await openProfile(tester);
      await typeName(tester, 'Ana María');

      await tapBack(tester);
      await tapText(tester, _discard);

      expect(find.byType(ProfileScreen), findsNothing);
      expect(harness.profile.names, isEmpty);
    });

    testWidgets('system back with an unsaved name asks too', (tester) async {
      await openProfile(tester);
      await typeName(tester, 'Ana María');

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text(_discardTitle), findsOneWidget);
      await tapText(tester, _discard);
      expect(find.byType(ProfileScreen), findsNothing);
    });

    testWidgets('a saved name leaves without asking', (tester) async {
      await openProfile(tester);
      await typeName(tester, 'Ana María');
      await tapText(tester, _save);
      expect(harness.profile.names, ['Ana María']);

      await tapBack(tester);

      expect(find.text(_discardTitle), findsNothing);
      expect(find.byType(ProfileScreen), findsNothing);
    });

    for (final brightness in Brightness.values) {
      testWidgets('meets the tap-target, label and contrast guidelines '
          '(${brightness.name})', (tester) async {
        final handle = tester.ensureSemantics();
        await harness.pump(
          tester,
          signedIn: true,
          alsoEnabled: {AppModule.redesignCobalto},
          brightness: brightness,
          location: AuthRoutes.profile,
        );

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }
  });

  group('delete-account dialog, flag ON: as strict as before', () {
    Finder confirmButton() => find.ancestor(
      of: find.text(_confirm),
      matching: find.byType(FilledButton),
    );

    Future<void> openDialog(WidgetTester tester) async {
      await openProfile(tester);
      await tapText(tester, _deleteEntry);
    }

    testWidgets('the destructive primary sits full width above Cancelar', (
      tester,
    ) async {
      await openDialog(tester);

      final confirm = tester.getRect(confirmButton());
      final cancel = tester.getRect(find.text(_cancel));
      expect(confirm.bottom, lessThanOrEqualTo(cancel.top));
      final dialog = tester.getRect(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(confirm.width, greaterThan(dialog.width / 2));
    });

    testWidgets('without the password nothing is deleted', (tester) async {
      await openDialog(tester);

      await tester.tap(confirmButton());
      await tester.pumpAndSettle();

      expect(harness.profile.deletePasswords, isEmpty);
      expect(find.text('Escribe este dato.'), findsWidgets);
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('a wrong password is refused and the account stays', (
      tester,
    ) async {
      harness.profile.deleteError = const ApiInvalidPassword();
      await openDialog(tester);

      await tester.enterText(inputLabeled(_password), syntheticPassword());
      await tester.tap(confirmButton());
      await tester.pumpAndSettle();

      expect(find.text('La contraseña no es correcta.'), findsOneWidget);
      expect(find.byType(GoodbyeScreen), findsNothing);
    });

    testWidgets('Cancelar closes it and deletes nothing', (tester) async {
      await openDialog(tester);

      await tapText(tester, _cancel);

      expect(find.byType(AlertDialog), findsNothing);
      expect(harness.profile.deletePasswords, isEmpty);
    });

    testWidgets('the current password deletes and says goodbye', (
      tester,
    ) async {
      await openDialog(tester);

      await tester.enterText(inputLabeled(_password), syntheticPassword());
      await tester.tap(confirmButton());
      await tester.pumpAndSettle();

      expect(harness.profile.deletePasswords, [syntheticPassword()]);
      expect(find.byType(GoodbyeScreen), findsOneWidget);
    });
  });

  group('flag OFF: the old look, unchanged', () {
    testWidgets('an app bar, no Cobalto cards, back without asking', (
      tester,
    ) async {
      await openProfile(tester, redesign: false);

      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text(_title)),
        findsOneWidget,
      );
      expect(find.text('Tus datos'), findsNothing);
      expect(find.text('AG'), findsNothing);
    });

    testWidgets('the dialog keeps Cancelar before the primary in one row', (
      tester,
    ) async {
      await openProfile(tester, redesign: false);
      await tapText(tester, _deleteEntry);

      final confirm = tester.getRect(
        find.ancestor(
          of: find.text(_confirm),
          matching: find.byType(FilledButton),
        ),
      );
      final cancel = tester.getRect(find.text(_cancel));
      expect(cancel.right, lessThanOrEqualTo(confirm.left));
    });
  });
}
