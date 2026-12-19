import 'package:control_contable/api/generated/models/document_draft_direction.dart';
import 'package:control_contable/core/widgets/cobalto/confidence_chip.dart';
import 'package:control_contable/features/ai_assist/application/ai_scan_controller.dart';
import 'package:control_contable/features/ai_assist/presentation/cobalto/ai_consent_cobalto.dart';
import 'package:control_contable/features/ai_assist/presentation/cobalto/ai_scan_sheet_cobalto.dart';
import 'package:control_contable/l10n/app_localizations_es.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ai_cobalto_fakes.dart';

final _l10n = AppLocalizationsEs();

void main() {
  late AiScanController controller;
  late List<String> calls;

  setUp(() {
    controller = AiScanController(repository: FakeAiRepository());
    calls = [];
  });

  tearDown(() => controller.dispose());

  Future<void> pumpSheet(
    WidgetTester tester, {
    bool animate = true,
    double textScale = 1,
  }) => pumpAi(
    tester,
    CobaltoScanSheet(
      controller: controller,
      expectedDirection: DocumentDraftDirection.expense,
      onAccept: () => calls.add('accept'),
      onCancelConsent: () => calls.add('cancel'),
      onRetry: () => calls.add('retry'),
      onDraft: () => calls.add('draft'),
      onClose: () => calls.add('close'),
      onUpgrade: () => calls.add('upgrade'),
    ),
    golden: aiCase('scan', textScale: textScale),
    sheet: true,
    animate: animate,
  );

  /// The row of the read field [label].
  Finder row(String label) => find.ancestor(
    of: find.text(label),
    matching: find.byKey(CobaltoScanSheet.rowKey),
  );

  group('RD-6.2 consent', () {
    testWidgets('the Cobalto notice with the scan body; accept and cancel', (
      tester,
    ) async {
      controller.status = AiScanStatus.needsConsent;
      await pumpSheet(tester);

      expect(find.byType(CobaltoAiConsent), findsOneWidget);
      expect(find.text(_l10n.aiScanPrivacyBody), findsOneWidget);

      await tester.tap(find.text(_l10n.aiScanAccept));
      await tester.tap(find.text(_l10n.aiScanCancel));
      expect(calls, ['accept', 'cancel']);
    });
  });

  group('RD-6.2 progress', () {
    testWidgets('reading, with a labelled progress bar and the quota line', (
      tester,
    ) async {
      controller
        ..status = AiScanStatus.uploading
        ..quota = aiQuota();
      await pumpSheet(tester, animate: false);

      expect(find.text(_l10n.aiScanAction), findsOneWidget);
      expect(find.text(_l10n.aiScanProgress), findsOneWidget);
      expect(find.bySemanticsLabel(_l10n.aiScanProgress), findsWidgets);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text(_l10n.aiScanQuota(3, 10)), findsOneWidget);
      expect(find.text(_l10n.aiScanUseData), findsNothing);
    });

    testWidgets('no quota line until the quota is known', (tester) async {
      controller.status = AiScanStatus.loadingQuota;
      await pumpSheet(tester, animate: false);

      expect(find.text(_l10n.aiScanProgress), findsOneWidget);
      expect(find.textContaining('Escaneos:'), findsNothing);
    });
  });

  group('RD-6.2 review', () {
    testWidgets('each read value with its confidence chip; the server quota', (
      tester,
    ) async {
      controller
        ..status = AiScanStatus.complete
        ..result = aiDraft;
      await pumpSheet(tester);

      expect(find.text(_l10n.aiScanReviewPrompt), findsOneWidget);
      expect(find.text(_l10n.aiScanQuota(4, 10)), findsOneWidget);
      expect(find.byKey(CobaltoScanSheet.rowKey), findsNWidgets(6));
      expect(
        find.descendant(
          of: row('Nombre del emisor'),
          matching: find.text('Papelería Lumen'),
        ),
        findsOneWidget,
      );
      // Amounts are the server's centavos, formatted, never summed here.
      expect(find.text(r'$1,250.00'), findsOneWidget);
      expect(find.text(r'$200.00'), findsOneWidget);
      expect(find.text(r'$1,450.00'), findsOneWidget);
      expect(find.text('9 dic 2026'), findsOneWidget);
      final chips = tester
          .widgetList<CobaltoConfidenceChip>(find.byType(CobaltoConfidenceChip))
          .map((chip) => chip.level);
      expect(
        chips.where((level) => level == ConfidenceLevel.low),
        hasLength(1),
      );
      expect(
        chips.where((level) => level == ConfidenceLevel.high),
        hasLength(5),
      );
    });

    testWidgets('a low-confidence value is flagged with the review copy', (
      tester,
    ) async {
      controller
        ..status = AiScanStatus.complete
        ..result = aiDraft;
      await pumpSheet(tester);

      final low = row('RFC del emisor');
      expect(
        find.descendant(
          of: low,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is CobaltoConfidenceChip &&
                widget.level == ConfidenceLevel.low,
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: low,
          matching: find.text(_l10n.aiDraftReviewField('RFC del emisor')),
        ),
        findsOneWidget,
      );
      expect(
        find.text(_l10n.aiDraftReviewField('nombre del emisor')),
        findsNothing,
      );
    });

    testWidgets('the other-form note and the server warnings', (tester) async {
      controller
        ..status = AiScanStatus.complete
        ..result = aiDraftOtherForm;
      await pumpSheet(tester);

      expect(find.text(_l10n.aiScanOtherForm), findsOneWidget);
      expect(
        find.text('El RFC receptor no coincide con el tuyo.'),
        findsOneWidget,
      );
    });

    testWidgets('use the data or capture by hand', (tester) async {
      controller
        ..status = AiScanStatus.complete
        ..result = aiDraft;
      await pumpSheet(tester);

      await tester.ensureVisible(find.text(_l10n.aiScanUseData));
      await tester.tap(find.text(_l10n.aiScanUseData));
      await tester.ensureVisible(find.text(_l10n.aiScanManualEntry));
      await tester.tap(find.text(_l10n.aiScanManualEntry));
      expect(calls, ['draft', 'close']);
    });

    testWidgets('a11y: a row reads label, value and confidence as one', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      controller
        ..status = AiScanStatus.complete
        ..result = aiDraft;
      await pumpSheet(tester);

      expect(
        find.bySemanticsLabel(RegExp(r'^Total: 1,450 pesos.*Confianza alta$')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          RegExp(
            '^RFC del emisor: ABC010101AB1.*Confianza baja.*'
            'Revisa este dato: RFC del emisor',
          ),
        ),
        findsOneWidget,
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semantics.dispose();
    });
  });

  group('RD-6.2 errors', () {
    testWidgets('quota exhausted: the same copy, the quota and the upgrade', (
      tester,
    ) async {
      controller
        ..status = AiScanStatus.failed
        ..failure = AiScanFailure.quotaExhaustedUpgrade
        ..quota = aiQuota(upgradeRequired: true);
      await pumpSheet(tester);

      expect(find.text(_l10n.aiScanErrorQuotaUpgrade), findsOneWidget);
      expect(find.text(_l10n.aiScanQuota(3, 10)), findsOneWidget);
      await tester.tap(find.text(_l10n.aiScanUpgrade));
      expect(calls, ['upgrade']);
    });

    testWidgets('a failed read: its copy, retry and manual entry', (
      tester,
    ) async {
      controller
        ..status = AiScanStatus.failed
        ..failure = AiScanFailure.connectionFailed;
      await pumpSheet(tester);

      expect(find.text(_l10n.aiScanErrorConnection), findsOneWidget);
      expect(find.text(_l10n.aiScanUpgrade), findsNothing);
      await tester.tap(find.text(_l10n.aiScanRetry));
      await tester.tap(find.text(_l10n.aiScanManualEntry));
      expect(calls, ['retry', 'close']);
    });

    testWidgets('the error is announced', (tester) async {
      final semantics = tester.ensureSemantics();
      controller
        ..status = AiScanStatus.failed
        ..failure = AiScanFailure.rateLimited
        ..retryAfterSeconds = 30;
      await pumpSheet(tester);

      expect(
        tester.getSemantics(find.text(_l10n.aiScanErrorRateLimited(30))),
        matchesSemantics(
          label: _l10n.aiScanErrorRateLimited(30),
          isLiveRegion: true,
        ),
      );
      semantics.dispose();
    });
  });

  testWidgets('RD-6.2 no overflow at 2× text in any state', (tester) async {
    final states = <void Function()>[
      () => controller.status = AiScanStatus.uploading,
      () => controller
        ..status = AiScanStatus.complete
        ..result = aiDraftOtherForm,
      () => controller
        ..status = AiScanStatus.failed
        ..failure = AiScanFailure.quotaExhaustedUpgrade
        ..quota = aiQuota(upgradeRequired: true),
    ];
    for (final state in states) {
      state();
      await pumpSheet(tester, animate: false, textScale: 2);
      expect(tester.takeException(), isNull);
    }
  });
}
