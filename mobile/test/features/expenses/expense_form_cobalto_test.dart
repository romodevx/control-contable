import 'dart:async';

import 'package:control_contable/core/access/read_only_access.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/core/router/app_router.dart';
import 'package:control_contable/core/widgets/cobalto/form_card.dart';
import 'package:control_contable/core/widgets/cobalto/page_header.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_scan_action.dart';
import 'package:control_contable/features/expenses/expenses_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../taxpayers/pump_onboarding.dart' show tapText, typeInto;
import '../taxpayers/taxpayers_fakes.dart' show detail;
import 'expenses_fakes.dart';
import 'pump_expenses.dart';

const _amount = 'Monto sin IVA';
const _cobaltoTitle = 'Capturar gasto';
const _cobaltoSave = 'Guardar gasto';
const _deductibleHeading = '¿Es deducible?';

void main() {
  late ExpensesHarness harness;

  setUp(() => harness = ExpensesHarness());

  /// Opens the new-expense page from the list, the redesign [cobalto] or
  /// not, with [extra] modules on.
  Future<void> pumpForm(
    WidgetTester tester, {
    bool cobalto = true,
    Set<AppModule> extra = const {},
  }) async {
    await harness.pump(
      tester,
      taxpayer: anaOneRegime,
      extraModules: {if (cobalto) AppModule.redesignCobalto, ...extra},
    );
    unawaited(
      harness.container
          .read(appRouterProvider)
          .push<void>(ExpensesRoutes.create),
    );
    await tester.pumpAndSettle();
  }

  Future<void> fillSoftware(WidgetTester tester) async {
    await pickCategory(tester, 'Software y suscripciones');
    await typeInto(tester, _amount, '500');
  }

  group('RD-5.2 flag', () {
    testWidgets('ON: the Cobalto page, its header, cards and primary', (
      tester,
    ) async {
      await pumpForm(tester);

      expect(find.byType(CobaltoPageHeader), findsOneWidget);
      expect(find.text(_cobaltoTitle), findsOneWidget);
      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Datos del gasto'), findsOneWidget);
      expect(find.text('Montos'), findsOneWidget);
      expect(find.text(_deductibleHeading), findsOneWidget);
      expect(find.text(_cobaltoSave), findsOneWidget);
      expect(find.text('Guardar y crear otro'), findsOneWidget);
    });

    testWidgets('OFF: the old page is unchanged', (tester) async {
      await pumpForm(tester, cobalto: false);

      expect(find.text('Nuevo gasto'), findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byType(CobaltoPageHeader), findsNothing);
      expect(find.text(_cobaltoTitle), findsNothing);
    });

    testWidgets('ON: the mandatory legend sits in "¿Es deducible?" with the '
        'category hint', (tester) async {
      await pumpForm(tester);
      await pickCategory(tester, 'Software y suscripciones');

      final card = find.ancestor(
        of: find.text(_deductibleHeading),
        matching: find.byType(CobaltoFormCard),
      );
      expect(
        find.descendant(of: card, matching: find.byType(EstimateLegend)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text(expenseLegend)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.byKey(const ValueKey('category-hint')),
        ),
        findsOneWidget,
      );
    });

    testWidgets('ON: the AI scan entry is the existing one, only with '
        'module_aiassist', (tester) async {
      await pumpForm(tester, extra: {AppModule.aiAssist});

      expect(find.byType(AiScanAction), findsOneWidget);
      expect(find.text('Escanear factura'), findsOneWidget);
    });

    testWidgets('ON without module_aiassist: no scan entry', (tester) async {
      await pumpForm(tester);

      expect(find.text('Escanear factura'), findsNothing);
    });
  });

  group('RD-5.2 behavior kept', () {
    testWidgets('a missing category is refused', (tester) async {
      await pumpForm(tester);
      await typeInto(tester, _amount, '500');

      await tapText(tester, _cobaltoSave);

      expect(find.text('Elige una opción.'), findsWidgets);
      expect(harness.expenses.creates, isEmpty);
      expect(harness.location, ExpensesRoutes.create);
    });

    testWidgets('a valid expense saves once and returns to the list', (
      tester,
    ) async {
      await pumpForm(tester);
      await fillSoftware(tester);

      await tapText(tester, _cobaltoSave);

      expect(harness.expenses.creates.single.amountCents, 50000);
      expect(harness.location, ExpensesRoutes.list);
    });

    testWidgets('a read-only account (402) gets the read-only paywall', (
      tester,
    ) async {
      harness.expenses.failNext['create'] = const ApiEntitlementRequired();
      await pumpForm(tester);
      await fillSoftware(tester);

      await tapText(tester, _cobaltoSave);

      expect(find.text('Tu cuenta es de solo consulta'), findsOneWidget);
      expect(harness.container.read(readOnlyAccessProvider), isTrue);
    });

    testWidgets('a spent trial cap names the expenses cap', (tester) async {
      harness.expenses.failNext['create'] = ApiEntitlementRequired(
        details: [detail('expenses_remaining', 'trial_cap_reached')],
      );
      await pumpForm(tester);
      await fillSoftware(tester);

      await tapText(tester, _cobaltoSave);

      expect(find.text('Llegaste al límite de gastos de prueba'), findsOne);
      expect(harness.location, ExpensesRoutes.create);
    });

    testWidgets('closing a dirty form asks before discarding', (tester) async {
      await pumpForm(tester);
      await typeInto(tester, _amount, '500');

      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      expect(find.text('¿Descartar este gasto?'), findsOneWidget);
    });
  });

  group('RD-5.2 accessibility', () {
    testWidgets('the close control is a 44 pt named button; the title and '
        'cards are headings', (tester) async {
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
      for (final heading in [
        _cobaltoTitle,
        'Datos del gasto',
        'Montos',
        _deductibleHeading,
      ]) {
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
