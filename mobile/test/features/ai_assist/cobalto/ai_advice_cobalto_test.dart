import 'dart:async';

import 'package:control_contable/api/generated/models/deductibility_advice.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_request.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/widgets/cobalto/verdict_pill.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_advice_action.dart';
import 'package:control_contable/features/ai_assist/presentation/cobalto/ai_advice_cobalto.dart';
import 'package:control_contable/features/ai_assist/presentation/cobalto/ai_consent_cobalto.dart';
import 'package:control_contable/l10n/app_localizations_es.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/flag_variants.dart';
import 'ai_cobalto_fakes.dart';

final _l10n = AppLocalizationsEs();

void main() {
  late FakeAiRepository repository;

  setUp(() => repository = FakeAiRepository());

  Future<void> pumpAdvice(
    WidgetTester tester, {
    Set<AppModule> flags = const {
      AppModule.aiAssist,
      AppModule.redesignCobalto,
    },
    DeductibilityAdviceRequest? request = aiAdviceRequest,
    double textScale = 1,
  }) => pumpAi(
    tester,
    AiAdviceAction(taxpayerId: 'tp-1', request: () => request),
    golden: aiCase('advice', flags: flags, textScale: textScale),
    overrides: [aiAssistRepositoryProvider.overrideWithValue(repository)],
  );

  Future<void> ask(WidgetTester tester) async {
    await tester.tap(find.text(_l10n.cobaltoAdviceAsk));
    await tester.pumpAndSettle();
  }

  group('RD-6.3 flags', () {
    testWidgetsFlagOnOff(
      'module_aiassist gates every AI control of the block',
      AppModule.aiAssist,
      base: {AppModule.redesignCobalto},
      (tester, variant) async {
        await pumpAdvice(tester, flags: variant.enabled);

        expect(
          find.byType(CobaltoAdviceBlock),
          variant.isOn ? findsOneWidget : findsNothing,
        );
        expect(
          find.text(_l10n.cobaltoAdviceAsk),
          variant.isOn ? findsOneWidget : findsNothing,
        );
        expect(find.text(_l10n.aiAdviceAction), findsNothing);
      },
    );

    testWidgets('redesign OFF: the old entry and its sheet, unchanged', (
      tester,
    ) async {
      await pumpAdvice(tester, flags: {AppModule.aiAssist});

      expect(find.byType(CobaltoAdviceBlock), findsNothing);
      expect(find.text(_l10n.cobaltoAdviceAsk), findsNothing);
      await tester.tap(find.text(_l10n.aiAdviceAction));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text(_l10n.aiAdviceVerdictParcial), findsOneWidget);
    });
  });

  group('RD-6.3 answer', () {
    testWidgets('inline: verdict, reasons, conditions, the server basis, '
        'the legend right after and the quota', (tester) async {
      await pumpAdvice(tester);
      await ask(tester);

      expect(find.byType(BottomSheet), findsNothing);
      expect(repository.adviceRequests, [aiAdviceRequest]);
      expect(
        find.descendant(
          of: find.byType(CobaltoVerdictPill),
          matching: find.text(_l10n.aiAdviceVerdictParcial),
        ),
        findsOneWidget,
      );
      expect(find.text(aiAdvice.reasons.single), findsOneWidget);
      expect(find.text(_l10n.aiAdviceConditions), findsOneWidget);
      expect(find.text(aiAdvice.conditions.single), findsOneWidget);
      expect(find.text(_l10n.aiAdviceLegalBasis('LISR 28')), findsOneWidget);
      final legend = tester.widget<EstimateLegend>(find.byType(EstimateLegend));
      expect(legend.text, aiLegend);
      expect(find.text(_l10n.aiAdviceQuota(3, 10)), findsOneWidget);
    });

    testWidgets('the legend is the next block after the advice content', (
      tester,
    ) async {
      await pumpAdvice(tester);
      await ask(tester);

      final column = tester.widget<Column>(
        find.byKey(CobaltoAdviceBlock.answerKey),
      );
      final kinds = column.children.map((child) => child.runtimeType).toList();
      final legendAt = kinds.indexOf(EstimateLegend);
      final basisAt = column.children.indexWhere(
        (child) => child.key == CobaltoAdviceBlock.basisKey,
      );
      expect(legendAt, greaterThan(0));
      expect(basisAt, legendAt - 1);
    });

    testWidgets('no legal basis from the server: none is shown', (
      tester,
    ) async {
      repository.adviceAnswers
        ..clear()
        ..add(aiAdviceNoBasis);
      await pumpAdvice(tester);
      await ask(tester);

      expect(find.text(_l10n.aiAdviceVerdictDeducible), findsOneWidget);
      expect(find.textContaining('Fundamento'), findsNothing);
      expect(find.byType(EstimateLegend), findsOneWidget);
      // A rules-only answer spends no AI quota: no quota line.
      expect(find.textContaining('Consultas con IA'), findsNothing);
    });

    testWidgets('while asking: the progress copy, the button disabled', (
      tester,
    ) async {
      repository.pendingAdvice = Completer<DeductibilityAdvice>();
      await pumpAdvice(tester);
      await tester.tap(find.text(_l10n.cobaltoAdviceAsk));
      await tester.pump();

      expect(find.text(_l10n.aiAdviceProgress), findsOneWidget);
      expect(find.text(_l10n.cobaltoAdviceAsk), findsNothing);

      repository.pendingAdvice!.complete(aiAdvice);
      await tester.pumpAndSettle();
      expect(find.text(_l10n.aiAdviceVerdictParcial), findsOneWidget);
    });

    testWidgets('missing facts: the existing copy, no request', (tester) async {
      await pumpAdvice(tester, request: null);
      await ask(tester);

      expect(find.text(_l10n.aiAdviceMissingFacts), findsOneWidget);
      expect(repository.adviceRequests, isEmpty);
    });
  });

  group('RD-6.3 consent', () {
    setUp(
      () => repository.adviceAnswers
        ..clear()
        ..addAll([aiError(403, 'consent_required'), aiAdvice]),
    );

    testWidgets('the Cobalto notice; accepting records the server version '
        'and answers', (tester) async {
      await pumpAdvice(tester);
      await ask(tester);

      expect(find.byType(CobaltoAiConsent), findsOneWidget);
      expect(find.text(_l10n.aiAdvicePrivacyBody), findsOneWidget);

      await tester.tap(find.text(_l10n.aiScanAccept));
      await tester.pumpAndSettle();

      expect(find.byType(CobaltoAiConsent), findsNothing);
      expect(repository.consents, ['aviso-v3']);
      expect(repository.adviceRequests, hasLength(2));
      expect(find.text(_l10n.aiAdviceVerdictParcial), findsOneWidget);
    });

    testWidgets('declining sends nothing more and offers to ask again', (
      tester,
    ) async {
      await pumpAdvice(tester);
      await ask(tester);

      await tester.tap(find.text(_l10n.aiScanCancel));
      await tester.pumpAndSettle();

      expect(find.byType(CobaltoAiConsent), findsNothing);
      expect(repository.consents, isEmpty);
      expect(repository.adviceRequests, hasLength(1));
      expect(find.text(_l10n.cobaltoAdviceAsk), findsOneWidget);
    });
  });

  group('RD-6.3 unavailable', () {
    testWidgets('quota exhausted: how much was used, no retry', (tester) async {
      repository
        ..quota = aiQuota(adviceUsed: 10)
        ..adviceAnswers.clear()
        ..adviceAnswers.add(aiError(429, 'quota_exhausted'));
      await pumpAdvice(tester);
      await ask(tester);

      expect(
        find.text(
          '${_l10n.aiAdviceQuotaUsed(10, 10)} '
          '${_l10n.aiAdviceQuotaChooseCategory}',
        ),
        findsOneWidget,
      );
      expect(find.text(_l10n.aiScanRetry), findsNothing);
      expect(find.byType(EstimateLegend), findsNothing);
    });

    testWidgets('service down: its copy and a retry that asks again', (
      tester,
    ) async {
      repository.adviceAnswers
        ..clear()
        ..addAll([aiError(503, 'ai_unavailable'), aiAdvice]);
      await pumpAdvice(tester);
      await ask(tester);

      expect(find.text(_l10n.aiAdviceErrorUnavailable), findsOneWidget);
      await tester.tap(find.text(_l10n.aiScanRetry));
      await tester.pumpAndSettle();

      expect(repository.adviceRequests, hasLength(2));
      expect(find.text(_l10n.aiAdviceVerdictParcial), findsOneWidget);
    });
  });

  group('RD-6.3 a11y', () {
    testWidgets('the verdict and failures are announced; guidelines met', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpAdvice(tester);
      await ask(tester);

      expect(
        tester.getSemantics(find.byType(CobaltoVerdictPill)),
        matchesSemantics(
          label: _l10n.aiAdviceVerdictParcial,
          isLiveRegion: true,
        ),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semantics.dispose();
    });

    testWidgets('a failure is a live region', (tester) async {
      final semantics = tester.ensureSemantics();
      repository.adviceAnswers
        ..clear()
        ..add(aiError(503, 'ai_unavailable'));
      await pumpAdvice(tester);
      await ask(tester);

      expect(
        tester.getSemantics(find.text(_l10n.aiAdviceErrorUnavailable)),
        matchesSemantics(
          label: _l10n.aiAdviceErrorUnavailable,
          isLiveRegion: true,
        ),
      );
      semantics.dispose();
    });

    testWidgets('no overflow at 2× text', (tester) async {
      await pumpAdvice(tester, textScale: 2);
      await ask(tester);

      expect(tester.takeException(), isNull);
      expect(find.text(_l10n.aiAdviceVerdictParcial), findsOneWidget);
    });
  });
}
