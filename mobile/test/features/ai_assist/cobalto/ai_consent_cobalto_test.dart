import 'package:control_contable/core/widgets/cobalto/ai_badge.dart';
import 'package:control_contable/features/ai_assist/presentation/cobalto/ai_consent_cobalto.dart';
import 'package:control_contable/l10n/app_localizations_es.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ai_cobalto_fakes.dart';

/// The notice copy of the AI epic: RD-6.1 changes only the layout.
final _l10n = AppLocalizationsEs();

void main() {
  var accepted = 0;
  var cancelled = 0;

  setUp(() {
    accepted = 0;
    cancelled = 0;
  });

  Future<void> pumpConsent(WidgetTester tester, String body) => pumpAi(
    tester,
    CobaltoAiConsent(
      body: body,
      onAccept: () => accepted++,
      onCancel: () => cancelled++,
    ),
    sheet: true,
  );

  testWidgets('RD-6.1 the notice text is the current one, word for word', (
    tester,
  ) async {
    await pumpConsent(tester, _l10n.aiScanPrivacyBody);

    expect(find.text(_l10n.aiScanPrivacyTitle), findsOneWidget);
    expect(find.text(_l10n.aiScanPrivacyBody), findsOneWidget);
    expect(find.text(_l10n.aiScanReadPrivacy), findsOneWidget);
    expect(find.text(_l10n.aiScanAccept), findsOneWidget);
    expect(find.text(_l10n.aiScanCancel), findsOneWidget);
    expect(find.byType(CobaltoAiBadge), findsOneWidget);
  });

  testWidgets('RD-6.1 the advice notice keeps its own body', (tester) async {
    await pumpConsent(tester, _l10n.aiAdvicePrivacyBody);

    expect(find.text(_l10n.aiAdvicePrivacyBody), findsOneWidget);
    expect(find.text(_l10n.aiScanPrivacyBody), findsNothing);
  });

  testWidgets('RD-6.1 accept and decline call back once each', (tester) async {
    await pumpConsent(tester, _l10n.aiScanPrivacyBody);

    await tester.tap(find.text(_l10n.aiScanAccept));
    expect((accepted, cancelled), (1, 0));

    await tester.tap(find.text(_l10n.aiScanCancel));
    expect((accepted, cancelled), (1, 1));
  });

  testWidgets('RD-6.1 a11y: the title is a header, targets and contrast '
      'meet the guidelines', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpConsent(tester, _l10n.aiScanPrivacyBody);

    expect(
      tester.getSemantics(find.text(_l10n.aiScanPrivacyTitle)),
      matchesSemantics(label: _l10n.aiScanPrivacyTitle, isHeader: true),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    semantics.dispose();
  });

  testWidgets('RD-6.1 no overflow at 2× text', (tester) async {
    await pumpAi(
      tester,
      CobaltoAiConsent(
        body: _l10n.aiScanPrivacyBody,
        onAccept: () {},
        onCancel: () {},
      ),
      golden: aiCase('consent', textScale: 2),
      sheet: true,
    );

    expect(tester.takeException(), isNull);
    expect(find.text(_l10n.aiScanAccept), findsOneWidget);
  });
}
