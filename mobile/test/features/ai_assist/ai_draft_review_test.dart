import 'package:control_contable/api/generated/models/ai_quota_state.dart';
import 'package:control_contable/api/generated/models/document_draft.dart';
import 'package:control_contable/api/generated/models/document_draft_direction.dart';
import 'package:control_contable/api/generated/models/document_draft_fields.dart';
import 'package:control_contable/api/generated/models/document_draft_source.dart';
import 'package:control_contable/api/generated/models/draft_cents.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_draft_review.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'highlights low confidence values with an accessible review label',
    (tester) async {
      const draft = DocumentDraft(
        source: DocumentDraftSource.ai,
        direction: DocumentDraftDirection.expense,
        fields: DocumentDraftFields(
          totalCents: DraftCents(value: 9000, confidence: .5),
        ),
        suggestedCategoryCode: null,
        warnings: [],
        quota: AiQuotaState(
          used: 1,
          limit: 10,
          resetsAt: null,
          upgradeRequired: false,
        ),
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: AiDraftReview(draft: draft)),
        ),
      );

      expect(find.text('Revisa este dato: total'), findsOneWidget);
      expect(find.bySemanticsLabel('Revisa este dato: total'), findsOneWidget);
    },
  );
}
