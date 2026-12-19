import 'package:control_contable/api/generated/models/ai_quota_state.dart';
import 'package:control_contable/api/generated/models/document_draft.dart';
import 'package:control_contable/api/generated/models/document_draft_direction.dart';
import 'package:control_contable/api/generated/models/document_draft_fields.dart';
import 'package:control_contable/api/generated/models/document_draft_source.dart';
import 'package:control_contable/api/generated/models/document_draft_warning.dart';
import 'package:control_contable/api/generated/models/draft_cents.dart';
import 'package:control_contable/api/generated/models/warning_code.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_draft_review.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

DocumentDraft _draft({
  required DocumentDraftFields fields,
  List<DocumentDraftWarning> warnings = const [],
}) => DocumentDraft(
  source: DocumentDraftSource.ai,
  direction: DocumentDraftDirection.expense,
  fields: fields,
  suggestedCategoryCode: null,
  warnings: warnings,
  quota: const AiQuotaState(
    used: 1,
    limit: 10,
    resetsAt: null,
    upgradeRequired: false,
  ),
);

Future<void> _pump(WidgetTester tester, DocumentDraft draft) =>
    tester.pumpWidget(
      MaterialApp(
        locale: const Locale('es'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: AiDraftReview(draft: draft)),
      ),
    );

void main() {
  testWidgets(
    'highlights low confidence values with an accessible review label',
    (tester) async {
      await _pump(
        tester,
        _draft(
          fields: const DocumentDraftFields(
            totalCents: DraftCents(value: 9000, confidence: .5),
          ),
        ),
      );

      expect(find.text('Revisa este dato: total'), findsOneWidget);
      expect(find.bySemanticsLabel('Revisa este dato: total'), findsOneWidget);
    },
  );

  testWidgets('a value at the threshold is not flagged; just below it is', (
    tester,
  ) async {
    expect(lowConfidenceThreshold, .7);
    await _pump(
      tester,
      _draft(
        fields: const DocumentDraftFields(
          totalCents: DraftCents(value: 9000, confidence: .7),
          ivaCents: DraftCents(value: 1440, confidence: .69),
        ),
      ),
    );

    expect(find.text('Revisa este dato: total'), findsNothing);
    expect(find.text('Revisa este dato: IVA'), findsOneWidget);
  });

  testWidgets('renders every server warning message', (tester) async {
    await _pump(
      tester,
      _draft(
        fields: const DocumentDraftFields(),
        warnings: const [
          DocumentDraftWarning(
            code: WarningCode.rfcCheckDigitMismatch,
            message: 'El RFC del emisor no es válido',
          ),
          DocumentDraftWarning(
            code: WarningCode.duplicateCfdiUuid,
            message: 'Ya registraste este CFDI',
          ),
        ],
      ),
    );

    expect(find.text('El RFC del emisor no es válido'), findsOneWidget);
    expect(find.text('Ya registraste este CFDI'), findsOneWidget);
  });
}
