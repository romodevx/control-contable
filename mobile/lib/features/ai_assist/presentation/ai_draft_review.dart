import 'package:control_contable/api/generated/models/document_draft.dart';
import 'package:control_contable/api/generated/models/document_draft_fields.dart';
import 'package:flutter/material.dart';

/// Labels a returned draft and calls attention to low-confidence values.
class AiDraftReview extends StatelessWidget {
  /// Displays the review details for [draft].
  const new({required this.draft, super.key});

  /// Draft returned by the extraction endpoint.
  final DocumentDraft draft;

  @override
  Widget build(BuildContext context) {
    final lowConfidence = _lowConfidenceFields(draft.fields);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Chip(label: Text('Leído de la factura')),
        if (lowConfidence.isNotEmpty)
          for (final field in lowConfidence)
            Semantics(
              label: 'Revisa este dato: $field',
              // The label replaces the child text so it is announced once.
              excludeSemantics: true,
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                color: Theme.of(context).colorScheme.tertiaryContainer,
                child: Text('Revisa este dato: $field'),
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

  List<String> _lowConfidenceFields(DocumentDraftFields fields) => [
    if ((fields.issuedOn?.confidence ?? 1) < .7) 'fecha',
    if ((fields.issuerRfc?.confidence ?? 1) < .7) 'RFC del emisor',
    if ((fields.issuerName?.confidence ?? 1) < .7) 'nombre del emisor',
    if ((fields.receiverRfc?.confidence ?? 1) < .7) 'RFC del receptor',
    if ((fields.receiverName?.confidence ?? 1) < .7) 'nombre del receptor',
    if ((fields.subtotalCents?.confidence ?? 1) < .7) 'subtotal',
    if ((fields.ivaCents?.confidence ?? 1) < .7) 'IVA',
    if ((fields.isrWithheldCents?.confidence ?? 1) < .7) 'ISR retenido',
    if ((fields.ivaWithheldCents?.confidence ?? 1) < .7) 'IVA retenido',
    if ((fields.totalCents?.confidence ?? 1) < .7) 'total',
    if ((fields.cfdiUuid?.confidence ?? 1) < .7) 'UUID del CFDI',
    if ((fields.paymentMethod?.confidence ?? 1) < .7) 'forma de pago',
  ];
}
