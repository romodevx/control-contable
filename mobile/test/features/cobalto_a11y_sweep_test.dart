import 'dart:async';

import 'package:control_contable/api/generated/models/document_draft_direction.dart';
import 'package:control_contable/api/generated/models/taxpayer.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/router/app_router.dart';
import 'package:control_contable/features/ai_assist/application/ai_scan_controller.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:control_contable/features/ai_assist/presentation/cobalto/ai_scan_sheet_cobalto.dart';
import 'package:control_contable/features/annual/annual_routes.dart';
import 'package:control_contable/features/auth/auth_routes.dart';
import 'package:control_contable/features/expenses/expenses_routes.dart';
import 'package:control_contable/features/home/home_routes.dart';
import 'package:control_contable/features/incomes/incomes_routes.dart';
import 'package:control_contable/features/tax_engine/tax_engine_routes.dart';
import 'package:control_contable/features/taxpayers/data/active_taxpayer_store.dart';
import 'package:control_contable/features/taxpayers/data/taxpayers_repository.dart';
import 'package:control_contable/features/taxpayers/taxpayers_routes.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/cobalto_a11y.dart';
import 'ai_assist/cobalto/ai_cobalto_fakes.dart';
import 'ai_assist/fake_ai_assist_repository.dart';
import 'annual/pump_annual.dart';
import 'annual/pump_annual_inputs.dart';
import 'auth/pump_auth.dart';
import 'expenses/pump_expenses.dart' show ExpensesHarness;
import 'history/pump_history.dart';
import 'home/pump_shell.dart';
import 'incomes/pump_incomes.dart';
import 'reminders/pump_reminders.dart';
import 'tax_engine/estimate_fixtures.dart' show fixtureTaxpayerId;
import 'tax_engine/pump_estimate.dart';
import 'taxpayers/pump_onboarding.dart';
import 'taxpayers/taxpayers_fakes.dart';

const Set<AppModule> _redesign = {AppModule.redesignCobalto};

final Taxpayer _ana = taxpayer(
  regimes: [
    heldRegime('612', options: {'iva_fully_taxable': true}),
  ],
);

/// RD-11.1 a11y sweep: every Cobalto screen (the `watchRedesign` callers
/// and the shell tabs) at text ×2 in light and in dark, against the
/// Android 48 dp, iOS 44 pt and labeled tap-target guidelines and text
/// contrast, with no layout error. The onboarding steps, Login, Registro,
/// VerificarCorreo and "Nuevo régimen" run the same check in their own
/// suites (`cobalto_onboarding_test`, `cobalto_auth_test`,
/// `cobalto_add_regime_test`). Real TalkBack / VoiceOver passes are manual:
/// `docs/qa/cobalto-a11y-checklist.md`.
void main() {
  group('shell tabs', () {
    cobaltoA11ySweep('Inicio', (tester, _) => ShellHarness().pump(tester));
    cobaltoA11ySweep(
      'Movimientos',
      (tester, _) =>
          ShellHarness().pump(tester, location: CobaltoTabRoutes.movements),
    );
    cobaltoA11ySweep('Capturar sheet', (tester, _) async {
      final shell = ShellHarness();
      await shell.pump(tester);
      await shell.tapSlot(tester, 'Capturar');
    });
    cobaltoA11ySweep('Anual', (tester, brightness) async {
      final history = HistoryHarness();
      await history.pump(
        tester,
        redesign: true,
        location: null,
        brightness: brightness,
        modules: {...historyModules, AppModule.annual},
      );
      await history.go(tester, CobaltoTabRoutes.annual);
    });
    cobaltoA11ySweep(
      'Ajustes',
      (tester, brightness) => AuthHarness().pump(
        tester,
        signedIn: true,
        brightness: brightness,
        alsoEnabled: {
          ..._redesign,
          AppModule.taxpayers,
          AppModule.reminders,
          AppModule.aiAssist,
        },
        location: CobaltoTabRoutes.settings,
        overrides: [
          taxpayersRepositoryProvider.overrideWithValue(
            FakeTaxpayersRepository()..taxpayers.add(_ana),
          ),
          activeTaxpayerStoreProvider.overrideWithValue(
            InMemoryActiveTaxpayerStore(),
          ),
          aiAssistRepositoryProvider.overrideWithValue(
            FakeAiAssistRepository(),
          ),
        ],
      ),
    );
  });

  group('estimate and annual', () {
    cobaltoA11ySweep(
      'DetalleEstimado',
      (tester, brightness) => EstimateHarness().pump(
        tester,
        redesign: true,
        brightness: brightness,
      ),
    );
    cobaltoA11ySweep(
      'Cómo se calcula',
      (tester, brightness) => EstimateHarness().pump(
        tester,
        redesign: true,
        brightness: brightness,
        location: TaxEngineRoutes.breakdown(
          fixtureTaxpayerId,
          '2026-03',
          '612',
        ),
      ),
    );
    cobaltoA11ySweep('Tus datos fiscales', (tester, brightness) async {
      final estimate = EstimateHarness();
      await estimate.pump(tester, redesign: true, brightness: brightness);
      await estimate.push(
        tester,
        TaxEngineRoutes.taxInputs(
          fixtureTaxpayerId,
          '612',
          fiscalYear: 2026,
          field: 'prior_provisional_payments',
        ),
      );
    });
    cobaltoA11ySweep(
      'DetalleAnual',
      (tester, brightness) =>
          AnnualHarness().pump(tester, redesign: true, brightness: brightness),
    );
    final annualInputs = <String, String>{
      'Pagos provisionales': AnnualRoutes.filedPayments(
        fixtureTaxpayerId,
        2026,
        '612',
      ),
      'Deducciones personales': AnnualRoutes.personalDeductions(
        fixtureTaxpayerId,
        2026,
      ),
      'Nueva deducción': AnnualRoutes.newPersonalDeduction(
        fixtureTaxpayerId,
        2026,
      ),
      'Constancias de sueldos': AnnualRoutes.salaryStatements(
        fixtureTaxpayerId,
        2026,
      ),
    };
    for (final MapEntry(key: name, value: location) in annualInputs.entries) {
      cobaltoA11ySweep(
        name,
        (tester, _) => AnnualInputsHarness().pump(
          tester,
          location: location,
          redesign: true,
        ),
      );
    }
  });

  group('capture forms', () {
    cobaltoA11ySweep('Agregar ingreso', (tester, brightness) async {
      final incomes = IncomesHarness();
      await incomes.pump(
        tester,
        taxpayer: anaOneRegime,
        brightness: brightness,
        extraModules: _redesign,
      );
      unawaited(
        incomes.container
            .read(appRouterProvider)
            .push<void>(IncomesRoutes.create),
      );
      await tester.pumpAndSettle();
    });
    cobaltoA11ySweep('Capturar gasto', (tester, brightness) async {
      final expenses = ExpensesHarness();
      await expenses.pump(
        tester,
        taxpayer: anaOneRegime,
        brightness: brightness,
        extraModules: _redesign,
      );
      unawaited(
        expenses.container
            .read(appRouterProvider)
            .push<void>(ExpensesRoutes.create),
      );
      await tester.pumpAndSettle();
    });
  });

  group('account and settings', () {
    cobaltoA11ySweep(
      'Mi cuenta',
      (tester, brightness) => AuthHarness().pump(
        tester,
        signedIn: true,
        brightness: brightness,
        alsoEnabled: _redesign,
        location: AuthRoutes.profile,
      ),
    );
    cobaltoA11ySweep(
      'Contribuyentes',
      (tester, brightness) => OnboardingHarness().pump(
        tester,
        location: TaxpayersRoutes.settings(_ana.id),
        taxpayers: [_ana],
        brightness: brightness,
        alsoEnabled: _redesign,
      ),
    );
    cobaltoA11ySweep(
      'Opciones del régimen',
      (tester, brightness) => OnboardingHarness().pump(
        tester,
        location: TaxpayersRoutes.regimeOptions(_ana.id, '612'),
        taxpayers: [_ana],
        brightness: brightness,
        alsoEnabled: _redesign,
      ),
    );
    cobaltoA11ySweep(
      'Recordatorios',
      (tester, brightness) => RemindersHarness().pump(
        tester,
        modules: {...remindersModules, ..._redesign},
        brightness: brightness,
      ),
    );
  });

  group('AI scan sheet', () {
    final states = <String, void Function(AiScanController)>{
      'consent': (controller) => controller.status = AiScanStatus.needsConsent,
      'read values': (controller) => controller
        ..status = AiScanStatus.complete
        ..result = aiDraft,
      'failed': (controller) => controller.status = AiScanStatus.failed,
    };
    for (final MapEntry(key: name, value: arrange) in states.entries) {
      cobaltoA11ySweep('Escaneo: $name', (tester, brightness) async {
        final controller = AiScanController(repository: FakeAiRepository());
        addTearDown(controller.dispose);
        arrange(controller);
        await pumpAi(
          tester,
          CobaltoScanSheet(
            controller: controller,
            expectedDirection: DocumentDraftDirection.expense,
            onAccept: () {},
            onCancelConsent: () {},
            onRetry: () {},
            onDraft: () {},
            onClose: () {},
            onUpgrade: () {},
          ),
          golden: aiCase(
            'sweep',
            brightness: brightness,
            textScale: cobaltoSweepScale,
          ),
          sheet: true,
        );
      });
    }
  });
}
