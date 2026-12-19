import 'dart:async';

import 'package:control_contable/core/access/read_only_access.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/core/router/app_router.dart';
import 'package:control_contable/core/widgets/cobalto/form_card.dart';
import 'package:control_contable/core/widgets/cobalto/page_header.dart';
import 'package:control_contable/core/widgets/derived_withholding_card.dart';
import 'package:control_contable/features/incomes/incomes_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../taxpayers/pump_onboarding.dart' show tapText, typeInto;
import 'incomes_fakes.dart';
import 'pump_incomes.dart';

const _amount = 'Monto sin IVA';
const _cobaltoTitle = 'Agregar ingreso';
const _cobaltoSave = 'Guardar ingreso';
const _readOnlyTitle = 'Tu cuenta es de solo consulta';

void main() {
  late IncomesHarness harness;

  setUp(() => harness = IncomesHarness());

  /// Opens the new-income page from the list, the redesign [cobalto] or not.
  Future<void> pumpForm(WidgetTester tester, {bool cobalto = true}) async {
    await harness.pump(
      tester,
      taxpayer: anaOneRegime,
      extraModules: {if (cobalto) AppModule.redesignCobalto},
    );
    unawaited(
      harness.container
          .read(appRouterProvider)
          .push<void>(IncomesRoutes.create),
    );
    await tester.pumpAndSettle();
  }

  group('RD-5.1 flag', () {
    testWidgets('ON: the Cobalto page, its header, cards and primary', (
      tester,
    ) async {
      await pumpForm(tester);

      expect(find.byType(CobaltoPageHeader), findsOneWidget);
      expect(find.text(_cobaltoTitle), findsOneWidget);
      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Datos del ingreso'), findsOneWidget);
      expect(find.text('Montos'), findsOneWidget);
      expect(find.byType(CobaltoFormCard), findsNWidgets(2));
      expect(find.text(_cobaltoSave), findsOneWidget);
      expect(find.text('Guardar y crear otro'), findsOneWidget);
    });

    testWidgets('OFF: the old page is unchanged', (tester) async {
      await pumpForm(tester, cobalto: false);

      expect(find.text('Nuevo ingreso'), findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byType(CobaltoPageHeader), findsNothing);
      expect(find.text(_cobaltoTitle), findsNothing);
      expect(find.text('Guardar'), findsOneWidget);
    });

    testWidgets('ON: the amount, the total and the withholding card share '
        'the Montos card', (tester) async {
      await pumpForm(tester);

      final montos = find.ancestor(
        of: find.text('Montos'),
        matching: find.byType(CobaltoFormCard),
      );
      for (final inside in [
        find.text(_amount),
        find.textContaining('Total con IVA'),
        find.byType(DerivedWithholdingCard),
      ]) {
        expect(find.descendant(of: montos, matching: inside), findsOneWidget);
      }
    });
  });

  group('RD-5.1 behavior kept', () {
    testWidgets('an empty amount is refused on its field', (tester) async {
      await pumpForm(tester);

      await tapText(tester, _cobaltoSave);

      expect(find.text('Escribe este dato.'), findsWidgets);
      expect(harness.incomes.creates, isEmpty);
      expect(harness.location, IncomesRoutes.create);
    });

    testWidgets('a valid income saves once and returns to the list', (
      tester,
    ) async {
      await pumpForm(tester);
      await typeInto(tester, _amount, '1000');

      await tapText(tester, _cobaltoSave);

      expect(harness.incomes.creates.single.amountCents, 100000);
      expect(harness.location, IncomesRoutes.list);
    });

    testWidgets('a read-only account (402) gets the read-only paywall', (
      tester,
    ) async {
      harness.incomes.failNext['create'] = const ApiEntitlementRequired();
      await pumpForm(tester);
      await typeInto(tester, _amount, '1000');

      await tapText(tester, _cobaltoSave);

      expect(find.text(_readOnlyTitle), findsOneWidget);
      expect(harness.container.read(readOnlyAccessProvider), isTrue);
      expect(harness.location, IncomesRoutes.create);
    });

    testWidgets('closing a dirty form asks before discarding', (tester) async {
      await pumpForm(tester);
      await typeInto(tester, _amount, '1000');

      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      expect(find.text('¿Descartar este ingreso?'), findsOneWidget);
    });

    testWidgets('closing a clean form leaves at once', (tester) async {
      await pumpForm(tester);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      expect(harness.location, IncomesRoutes.list);
    });

    testWidgets('an edit keeps its title and one Guardar', (tester) async {
      harness.incomes.incomes.add(income(id: 'i-1'));
      await harness.pump(
        tester,
        taxpayer: anaOneRegime,
        extraModules: {AppModule.redesignCobalto},
      );
      unawaited(
        harness.container
            .read(appRouterProvider)
            .push<void>(IncomesRoutes.editOf('i-1')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Editar ingreso'), findsOneWidget);
      expect(find.text('Guardar'), findsOneWidget);
      expect(find.text('Guardar y crear otro'), findsNothing);
    });
  });

  group('RD-5.1 accessibility', () {
    testWidgets('the close control is a 44 pt named button and the title '
        'and cards are headings', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpForm(tester);

      final close = find.bySemanticsLabel('Cerrar');
      expect(
        tester.getSize(find.byType(IconButton)).shortestSide,
        greaterThanOrEqualTo(44),
      );
      expect(
        tester.getSemantics(close),
        isSemantics(label: 'Cerrar', isButton: true, hasTapAction: true),
      );
      for (final heading in [_cobaltoTitle, 'Datos del ingreso', 'Montos']) {
        expect(
          tester.getSemantics(find.text(heading)),
          isSemantics(isHeader: true),
          reason: heading,
        );
      }
      semantics.dispose();
    });
  });
}
