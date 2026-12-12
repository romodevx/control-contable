import 'package:control_contable/api/generated/models/document_draft.dart';
import 'package:control_contable/api/generated/models/document_draft_fields.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Values with a model confidence below this are flagged for review
/// (MODULE-aiassist §7).
const lowConfidenceThreshold = .7;

/// Labels a returned draft and calls attention to low-confidence values.
class AiDraftReview extends StatelessWidget {
  /// Displays the review details for [draft].
  const new({required this.draft, super.key});

  /// Draft returned by the extraction endpoint.
  final DocumentDraft draft;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final lowConfidence = _lowConfidenceFields(draft.fields, l10n);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Chip(label: Text(l10n.aiDraftReadFromInvoice)),
        if (lowConfidence.isNotEmpty)
          for (final field in lowConfidence)
            Semantics(
              label: l10n.aiDraftReviewField(field),
              // The label replaces the child text so it is announced once.
              excludeSemantics: true,
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                color: Theme.of(context).colorScheme.tertiaryContainer,
                child: Text(l10n.aiDraftReviewField(field)),
              ),
            ),
        if (draft.warnings.isNotEmpty)
          for (final warning in draft.warnings)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(warning.message),
            ),
      ],
    );
  }

  List<String> _lowConfidenceFields(
    DocumentDraftFields fields,
    AppLocalizations l10n,
  ) {
    bool low(num? confidence) => (confidence ?? 1) < lowConfidenceThreshold;
    return [
      if (low(fields.issuedOn?.confidence)) l10n.aiDraftFieldDate,
      if (low(fields.issuerRfc?.confidence)) l10n.aiDraftFieldIssuerRfc,
      if (low(fields.issuerName?.confidence)) l10n.aiDraftFieldIssuerName,
      if (low(fields.receiverRfc?.confidence)) l10n.aiDraftFieldReceiverRfc,
      if (low(fields.receiverName?.confidence)) l10n.aiDraftFieldReceiverName,
      if (low(fields.subtotalCents?.confidence)) l10n.aiDraftFieldSubtotal,
      if (low(fields.ivaCents?.confidence)) l10n.aiDraftFieldIva,
      if (low(fields.isrWithheldCents?.confidence))
        l10n.aiDraftFieldIsrWithheld,
      if (low(fields.ivaWithheldCents?.confidence))
        l10n.aiDraftFieldIvaWithheld,
      if (low(fields.totalCents?.confidence)) l10n.aiDraftFieldTotal,
      if (low(fields.cfdiUuid?.confidence)) l10n.aiDraftFieldCfdiUuid,
      if (low(fields.paymentMethod?.confidence)) l10n.aiDraftFieldPaymentMethod,
    ];
  }
}
