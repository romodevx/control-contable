import 'dart:async';

import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/router/app_router.dart';
import 'package:control_contable/core/widgets/cobalto/form_card.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:control_contable/features/ai_assist/presentation/cobalto/ai_advice_cobalto.dart';
import 'package:control_contable/features/expenses/application/expense_advice_request.dart';
import 'package:control_contable/features/expenses/expenses_routes.dart';
import 'package:control_contable/l10n/app_localizations_es.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/flag_variants.dart';
import '../ai_assist/cobalto/ai_cobalto_fakes.dart';
import 'expenses_fakes.dart';
import 'pump_expenses.dart';

final _l10n = AppLocalizationsEs();

const _id = 'e-ai';

/// The "¿Es deducible?" card.
Finder get _deductibleCard => find.ancestor(
  of: find.text(_l10n.cobaltoDeductibleSection),
  matching: find.byType(CobaltoFormCard),
);

void main() {
  late ExpensesHarness harness;
  late FakeAiRepository ai;

  setUp(() {
    harness = ExpensesHarness();
    ai = FakeAiRepository();
  });

  Future<void> pumpAt(
    WidgetTester tester,
    String location, {
    required Set<AppModule> modules,
  }) async {
    tester.view
      ..physicalSize = const Size(390, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await harness.pump(
      tester,
      taxpayer: anaOneRegime,
      extraModules: modules,
      location: null,
      overrides: [aiAssistRepositoryProvider.overrideWithValue(ai)],
    );
    unawaited(harness.container.read(appRouterProvider).push<void>(location));
    await tester.pumpAndSettle();
  }

  group('RD-6.3 DetalleGasto', () {
    setUp(
      () => harness.expenses.expenses.add(
        expense(
          id: _id,
          paidOn: '2026-10-08',
          description: 'Papelería Lumen',
          amountCents: 125000,
          ivaCents: 20000,
          totalCents: 145000,
        ),
      ),
    );

    testWidgetsFlagOnOff(
      'the AI block sits in "¿Es deducible?" only with module_aiassist',
      AppModule.aiAssist,
      base: {AppModule.redesignCobalto},
      (tester, variant) async {
        await pumpAt(
          tester,
          ExpensesRoutes.detailOf(_id),
          modules: variant.enabled,
        );

        expect(
          find.descendant(
            of: _deductibleCard,
            matching: find.byType(CobaltoAdviceBlock),
          ),
          variant.isOn ? findsOneWidget : findsNothing,
        );
        expect(
          find.text(_l10n.cobaltoAdviceAsk),
          variant.isOn ? findsOneWidget : findsNothing,
        );
        // The stored verdict and its legend show either way.
        expect(
          find.descendant(
            of: _deductibleCard,
            matching: find.text(_l10n.cobaltoDeductible),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: _deductibleCard,
            matching: find.byType(EstimateLegend),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('asking sends the stored facts and answers inline with the '
        'server legend', (tester) async {
      await pumpAt(
        tester,
        ExpensesRoutes.detailOf(_id),
        modules: {AppModule.redesignCobalto, AppModule.aiAssist},
      );
      await tester.tap(find.text(_l10n.cobaltoAdviceAsk));
      await tester.pumpAndSettle();

      final stored = harness.expenses.expenses.single;
      expect(ai.adviceRequests, [expenseAdviceRequest(stored)]);
      expect(ai.adviceRequests.single.amountCents, 145000);
      expect(
        find.descendant(
          of: _deductibleCard,
          matching: find.text(_l10n.aiAdviceVerdictParcial),
        ),
        findsOneWidget,
      );
      // The advice carries its own server legend, inside the block.
      expect(
        find.descendant(
          of: find.byType(CobaltoAdviceBlock),
          matching: find.byWidgetPredicate(
            (widget) => widget is EstimateLegend && widget.text == aiLegend,
          ),
        ),
        findsOneWidget,
      );
    });
  });

  group('RD-6.3 Capturar', () {
    testWidgetsFlagOnOff(
      'the AI block sits in "¿Es deducible?" only with module_aiassist',
      AppModule.aiAssist,
      base: {AppModule.redesignCobalto},
      (tester, variant) async {
        await pumpAt(tester, ExpensesRoutes.create, modules: variant.enabled);

        expect(
          find.descendant(
            of: _deductibleCard,
            matching: find.byType(CobaltoAdviceBlock),
          ),
          variant.isOn ? findsOneWidget : findsNothing,
        );
        // Only the card heading says "¿Es deducible?": no old entry.
        expect(
          find.widgetWithText(TextButton, _l10n.aiAdviceAction),
          findsNothing,
        );
      },
    );

    testWidgets('incomplete facts: the existing copy inline, no request', (
      tester,
    ) async {
      await pumpAt(
        tester,
        ExpensesRoutes.create,
        modules: {AppModule.redesignCobalto, AppModule.aiAssist},
      );
      await tester.ensureVisible(find.text(_l10n.cobaltoAdviceAsk));
      await tester.tap(find.text(_l10n.cobaltoAdviceAsk));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: _deductibleCard,
          matching: find.text(_l10n.aiAdviceMissingFacts),
        ),
        findsOneWidget,
      );
      expect(ai.adviceRequests, isEmpty);
    });

    testWidgets('redesign OFF: the old entry, no inline block', (tester) async {
      await pumpAt(
        tester,
        ExpensesRoutes.create,
        modules: {AppModule.aiAssist},
      );

      expect(find.byType(CobaltoAdviceBlock), findsNothing);
      expect(
        find.widgetWithText(TextButton, _l10n.aiAdviceAction),
        findsOneWidget,
      );
    });
  });
}
