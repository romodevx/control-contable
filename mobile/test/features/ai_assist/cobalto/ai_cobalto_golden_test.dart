import 'package:control_contable/api/generated/models/document_draft_direction.dart';
import 'package:control_contable/core/widgets/cobalto/form_card.dart';
import 'package:control_contable/features/ai_assist/application/ai_scan_controller.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_advice_action.dart';
import 'package:control_contable/features/ai_assist/presentation/cobalto/ai_consent_cobalto.dart';
import 'package:control_contable/features/ai_assist/presentation/cobalto/ai_scan_sheet_cobalto.dart';
import 'package:control_contable/l10n/app_localizations_es.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';
import 'ai_cobalto_fakes.dart';

final _l10n = AppLocalizationsEs();

/// How one RD-6 state is drawn: the widget, whether it is a sheet, and
/// what the fake repository answers.
typedef _State = ({
  Widget Function(AiScanController scan) build,
  bool sheet,
  bool animate,
  void Function(FakeAiRepository repository)? arrange,
  bool ask,
});

CobaltoScanSheet _scanSheet(AiScanController controller) => CobaltoScanSheet(
  controller: controller,
  expectedDirection: DocumentDraftDirection.expense,
  onAccept: () {},
  onCancelConsent: () {},
  onRetry: () {},
  onDraft: () {},
  onClose: () {},
  onUpgrade: () {},
);

/// "¿Es deducible?" as the Cobalto form card holds it.
Widget _adviceCard(AiScanController _) => CobaltoFormCard(
  title: _l10n.cobaltoDeductibleSection,
  children: [
    AiAdviceAction(taxpayerId: 'tp-1', request: () => aiAdviceRequest),
  ],
);

/// Every RD-6 screen state with a golden.
final Map<String, _State> _states = {
  'ai_consent': (
    build: (_) => CobaltoAiConsent(
      body: _l10n.aiScanPrivacyBody,
      onAccept: () {},
      onCancel: () {},
    ),
    sheet: true,
    animate: true,
    arrange: null,
    ask: false,
  ),
  'ai_scanning': (
    build: (scan) => _scanSheet(
      scan
        ..status = AiScanStatus.uploading
        ..quota = aiQuota(),
    ),
    sheet: true,
    animate: false,
    arrange: null,
    ask: false,
  ),
  'ai_review': (
    build: (scan) => _scanSheet(
      scan
        ..status = AiScanStatus.complete
        ..result = aiDraft,
    ),
    sheet: true,
    animate: true,
    arrange: null,
    ask: false,
  ),
  'ai_scan_quota': (
    build: (scan) => _scanSheet(
      scan
        ..status = AiScanStatus.failed
        ..failure = AiScanFailure.quotaExhaustedUpgrade
        ..quota = aiQuota(upgradeRequired: true),
    ),
    sheet: true,
    animate: true,
    arrange: null,
    ask: false,
  ),
  'ai_advice_answer': (
    build: _adviceCard,
    sheet: false,
    animate: true,
    arrange: null,
    ask: true,
  ),
  'ai_advice_quota': (
    build: _adviceCard,
    sheet: false,
    animate: true,
    arrange: (repository) => repository
      ..quota = aiQuota(adviceUsed: 10)
      ..adviceAnswers.clear()
      ..adviceAnswers.add(aiError(429, 'quota_exhausted')),
    ask: true,
  ),
  'ai_advice_grounded': (
    build: _adviceCard,
    sheet: false,
    animate: true,
    arrange: (repository) => repository.adviceAnswers
      ..clear()
      ..add(aiAdviceGrounded),
    ask: true,
  ),
};

Future<void> _pump(WidgetTester tester, String name, GoldenCase golden) async {
  final state = _states[name]!;
  final repository = FakeAiRepository();
  state.arrange?.call(repository);
  final scan = AiScanController(repository: repository);
  addTearDown(scan.dispose);
  await pumpAi(
    tester,
    state.build(scan),
    golden: golden,
    sheet: state.sheet,
    animate: state.animate,
    overrides: [aiAssistRepositoryProvider.overrideWithValue(repository)],
  );
  if (state.ask) {
    await tester.tap(find.text(_l10n.cobaltoAdviceAsk));
    await tester.pumpAndSettle();
  }
}

void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('every RD-6 state renders without overflow at 1.3× and 2×', (
    tester,
  ) async {
    for (final name in _states.keys) {
      for (final scale in [1.3, 2.0]) {
        await _pump(tester, name, aiCase(name, textScale: scale));

        expect(tester.takeException(), isNull, reason: '$name ×$scale');
      }
    }
  });

  for (final name in _states.keys) {
    for (final golden in [
      aiCase(name),
      aiCase(name, brightness: Brightness.dark),
      aiCase(name, textScale: 1.3),
    ]) {
      testWidgets(
        'RD-6 golden [${golden.name}]',
        skip: goldenSkipReason != null,
        (tester) async {
          await _pump(tester, name, golden);

          await expectLater(
            find.byKey(aiScreenKey),
            matchesGoldenFile('goldens/${golden.fileName}.png'),
          );
        },
      );
    }
  }
}
