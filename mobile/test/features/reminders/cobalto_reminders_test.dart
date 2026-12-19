import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/widgets/cobalto/switch_row.dart';
import 'package:control_contable/features/reminders/domain/push_token.dart';
import 'package:control_contable/features/reminders/presentation/reminders_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pump_reminders.dart';
import 'reminders_fixtures.dart';

const String _master = 'Recibir recordatorios de pago';
const String _dueLabel = 'Avisarme el día del vencimiento';
const String _earlyLabel = 'Recordatorio anticipado';

const Set<AppModule> _cobalto = {
  ...remindersModules,
  AppModule.redesignCobalto,
};

Finder _masterRow() => find.widgetWithText(CobaltoSwitchRow, _master);

void _tall(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(400, 2400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  late RemindersHarness harness;

  setUp(() => harness = RemindersHarness());

  group('Recordatorios (RD-9.4), flag ON', () {
    testWidgets('a Cobalto header, the settings card and the due dates', (
      tester,
    ) async {
      _tall(tester);
      await harness.pump(tester, modules: _cobalto);

      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Recordatorios'), findsOneWidget);
      expect(find.bySemanticsLabel('Regresar'), findsOneWidget);
      expect(find.text('Cómo y cuándo te avisamos'), findsOneWidget);
      expect(_masterRow(), findsOneWidget);
      expect(find.widgetWithText(SwitchListTile, _master), findsNothing);
      expect(find.text('Próximos vencimientos'), findsOneWidget);
      // Not features (§7): no email channel, no "días antes".
      expect(find.text('Correo'), findsNothing);
      expect(find.text('Avísame antes'), findsNothing);
    });

    testWidgets('turning it on prompts, registers, saves and shows the '
        'details', (tester) async {
      _tall(tester);
      await harness.pump(tester, modules: _cobalto);

      await tester.tap(_masterRow());
      await tester.pumpAndSettle();

      expect(harness.messaging.prompts, 1);
      expect(harness.repository.puts.single.enabled, isTrue);
      expect(find.text(_earlyLabel), findsOneWidget);
      expect(find.text(_dueLabel), findsOneWidget);
    });

    testWidgets('a detail change autosaves and says so', (tester) async {
      _tall(tester);
      harness.repository.settings = defaultSettings.copyWith(enabled: true);
      harness.messaging.status = PushPermission.granted;
      await harness.pump(tester, modules: _cobalto);

      await tester.tap(find.widgetWithText(SwitchListTile, _dueLabel));
      await tester.pumpAndSettle();

      expect(harness.repository.puts.single.onDueDate, isFalse);
      expect(find.text('Guardado.'), findsOneWidget);
    });

    testWidgets('the back control returns', (tester) async {
      await harness.pump(tester, modules: _cobalto);

      await tester.tap(find.bySemanticsLabel('Regresar'));
      await tester.pumpAndSettle();

      expect(find.byType(RemindersScreen), findsNothing);
    });

    for (final brightness in Brightness.values) {
      testWidgets('meets the tap-target, label and contrast guidelines '
          '(${brightness.name})', (tester) async {
        _tall(tester);
        harness.repository.settings = defaultSettings.copyWith(enabled: true);
        harness.messaging.status = PushPermission.granted;
        final handle = tester.ensureSemantics();
        await harness.pump(tester, modules: _cobalto, brightness: brightness);

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }
  });

  group('flag OFF: the old look, unchanged', () {
    testWidgets('an app bar and the master as a list switch', (tester) async {
      await harness.pump(tester);

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Recordatorios'),
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(SwitchListTile, _master), findsOneWidget);
      expect(find.byType(CobaltoSwitchRow), findsNothing);
    });
  });
}
