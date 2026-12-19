import 'package:control_contable/api/generated/models/activity_link.dart';
import 'package:control_contable/api/generated/models/deductibility_advice.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/links/url_opener.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:control_contable/features/ai_assist/presentation/advice_fundamento.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_advice_action.dart';
import 'package:control_contable/l10n/app_localizations_es.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/cobalto_a11y.dart';
import 'cobalto/ai_cobalto_fakes.dart';

final _l10n = AppLocalizationsEs();

const Set<AppModule> _cobalto = {AppModule.aiAssist, AppModule.redesignCobalto};
const Set<AppModule> _legacy = {AppModule.aiAssist};

/// The two looks of the advice: Cobalto inline and the legacy sheet.
const Map<String, Set<AppModule>> _looks = {
  'Cobalto': _cobalto,
  'legacy': _legacy,
};

void main() {
  late FakeAiRepository repository;
  late List<Uri> opened;
  late bool opens;

  setUp(() {
    repository = FakeAiRepository();
    opened = [];
    opens = true;
  });

  void answer(DeductibilityAdvice advice) => repository.adviceAnswers
    ..clear()
    ..add(advice);

  /// Shows the advice in the look of [flags]: asks inline (Cobalto) or
  /// opens the sheet (legacy).
  Future<void> showAdvice(
    WidgetTester tester, {
    Set<AppModule> flags = _cobalto,
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    await pumpAi(
      tester,
      AiAdviceAction(taxpayerId: 'tp-1', request: () => aiAdviceRequest),
      golden: aiCase(
        'fundamento',
        flags: flags,
        brightness: brightness,
        textScale: textScale,
      ),
      overrides: [
        aiAssistRepositoryProvider.overrideWithValue(repository),
        urlOpenerProvider.overrideWithValue((url) async {
          opened.add(url);
          return opens;
        }),
      ],
    );
    final entry = flags.contains(AppModule.redesignCobalto)
        ? _l10n.cobaltoAdviceAsk
        : _l10n.aiAdviceAction;
    await tester.tap(find.text(entry));
    await tester.pumpAndSettle();
  }

  for (final MapEntry(key: look, value: flags) in _looks.entries) {
    group('LG-3.4 $look', () {
      testWidgets('with citations: "Fundamento" lists each one and the '
          'version stamp, not the plain legal basis', (tester) async {
        answer(aiAdviceGrounded);
        await showAdvice(tester, flags: flags);

        expect(find.byType(AdviceFundamento), findsOneWidget);
        expect(find.text(_l10n.adviceFundamentoTitle), findsOneWidget);
        expect(
          find.text(
            _l10n.adviceCitationTitle('LISR', 'Artículo 27, fracción I'),
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            _l10n.adviceCitationTitle(
              _l10n.adviceCitationAnnex('7'),
              'Regla 2.1',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.text(_l10n.adviceCorpusStamp('2027', '2027.0')),
          findsOneWidget,
        );
        expect(
          find.textContaining('vigente'),
          findsNothing,
          reason:
              'the RMF changes within the year; the stamp never claims '
              'the text is in force today',
        );
        expect(find.text(_l10n.aiAdviceLegalBasis('LISR 28')), findsNothing);
      });

      testWidgets('excerpts start collapsed and open one at a time', (
        tester,
      ) async {
        answer(aiAdviceGrounded);
        await showAdvice(tester, flags: flags);

        expect(find.text(aiCitationRule.excerpt), findsNothing);
        expect(find.text(aiCitationAnnex.excerpt), findsNothing);

        await tester.tap(find.text(_l10n.adviceCitationShowText).first);
        await tester.pumpAndSettle();

        expect(find.text(aiCitationRule.excerpt), findsOneWidget);
        expect(find.text(aiCitationAnnex.excerpt), findsNothing);
        expect(
          find.text(_l10n.adviceCitationPublished(DateTime(2026, 11, 13))),
          findsOneWidget,
        );

        await tester.tap(find.text(_l10n.adviceCitationHideText));
        await tester.pumpAndSettle();
        expect(find.text(aiCitationRule.excerpt), findsNothing);
      });

      testWidgets('"Ver en fuente oficial" opens the citation official URL', (
        tester,
      ) async {
        answer(aiAdviceGrounded);
        await showAdvice(tester, flags: flags);

        await tester.tap(find.text(_l10n.adviceCitationOfficialSource).last);
        await tester.pumpAndSettle();

        expect(opened, [Uri.parse(aiCitationAnnex.officialUrl)]);
        expect(find.text(_l10n.adviceCitationOpenFailed), findsNothing);
      });

      testWidgets('a non-https official URL is never opened', (tester) async {
        answer(
          aiAdviceGrounded.copyWith(
            citations: [
              aiCitationRule.copyWith(
                officialUrl: 'http://www.diputados.gob.mx/LISR',
              ),
            ],
          ),
        );
        await showAdvice(tester, flags: flags);

        await tester.tap(find.text(_l10n.adviceCitationOfficialSource).first);
        await tester.pumpAndSettle();

        expect(opened, isEmpty);
        expect(find.text(_l10n.adviceCitationOpenFailed), findsOneWidget);
      });

      testWidgets('a link that cannot open says so', (tester) async {
        opens = false;
        answer(aiAdviceGrounded);
        await showAdvice(tester, flags: flags);

        await tester.tap(find.text(_l10n.adviceCitationOfficialSource).first);
        await tester.pumpAndSettle();

        expect(opened, [Uri.parse(aiCitationRule.officialUrl)]);
        expect(find.text(_l10n.adviceCitationOpenFailed), findsOneWidget);
      });

      testWidgets('without citations (flag OFF or an older server): the '
          'legal basis exactly as before', (tester) async {
        answer(aiAdvice);
        await showAdvice(tester, flags: flags);

        expect(find.text(_l10n.aiAdviceLegalBasis('LISR 28')), findsOneWidget);
        expect(find.byType(AdviceFundamento), findsNothing);
        expect(find.text(_l10n.adviceFundamentoTitle), findsNothing);
        expect(find.byType(AdviceActivityLine), findsNothing);
      });

      testWidgets('citations without a corpus version: no stamp', (
        tester,
      ) async {
        answer(aiAdviceGrounded.copyWith(corpusVersion: null));
        await showAdvice(tester, flags: flags);

        expect(find.byType(AdviceFundamento), findsOneWidget);
        expect(find.textContaining('versión 2027'), findsNothing);
      });

      final activityLines = <ActivityLink?, String?>{
        ActivityLink.related: _l10n.adviceActivityRelated,
        ActivityLink.unrelated: _l10n.adviceActivityUnrelated,
        ActivityLink.unclear: _l10n.adviceActivityUnclear,
        ActivityLink.notEvaluated: null,
        null: null,
      };
      for (final MapEntry(key: link, value: line) in activityLines.entries) {
        testWidgets('activity link ${link?.json ?? 'absent'}: '
            '${line ?? 'no line'}', (tester) async {
          answer(aiAdviceGrounded.copyWith(activityLink: link));
          await showAdvice(tester, flags: flags);

          final lines = [
            _l10n.adviceActivityRelated,
            _l10n.adviceActivityUnrelated,
            _l10n.adviceActivityUnclear,
          ];
          for (final text in lines) {
            expect(
              find.text(text),
              text == line ? findsOneWidget : findsNothing,
            );
          }
        });
      }
    });
  }

  group('LG-3.4 a11y', () {
    testWidgets('the excerpt toggle announces collapsed, then expanded', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      answer(aiAdviceGrounded);
      await showAdvice(tester);

      final toggle = find.text(_l10n.adviceCitationShowText).first;
      expect(
        tester.getSemantics(toggle),
        isSemantics(
          label: _l10n.adviceCitationShowText,
          isButton: true,
          hasExpandedState: true,
          isExpanded: false,
        ),
      );

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.text(_l10n.adviceCitationHideText)),
        isSemantics(
          label: _l10n.adviceCitationHideText,
          isButton: true,
          hasExpandedState: true,
          isExpanded: true,
        ),
      );
      semantics.dispose();
    });

    testWidgets('every Fundamento control is at least 48 dp tall', (
      tester,
    ) async {
      answer(aiAdviceGrounded);
      await showAdvice(tester);

      for (final label in [
        _l10n.adviceCitationShowText,
        _l10n.adviceCitationOfficialSource,
      ]) {
        for (final element in find.text(label).evaluate()) {
          final button = find.ancestor(
            of: find.byWidget(element.widget),
            matching: find.byType(TextButton),
          );
          expect(
            tester.getSize(button.first).height,
            greaterThanOrEqualTo(AppSizes.cobaltoMinTarget),
          );
        }
      }
    });

    for (final MapEntry(key: look, value: flags) in _looks.entries) {
      cobaltoA11ySweep('LG-3.4 Fundamento ($look), excerpt open', (
        tester,
        brightness,
      ) async {
        answer(aiAdviceGrounded);
        await showAdvice(
          tester,
          flags: flags,
          brightness: brightness,
          textScale: cobaltoSweepScale,
        );
        await tester.tap(find.text(_l10n.adviceCitationShowText).first);
        await tester.pumpAndSettle();
      });
    }
  });
}
