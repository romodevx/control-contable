import 'package:control_contable/api/generated/models/document_draft.dart';
import 'package:control_contable/api/generated/models/document_draft_direction.dart';
import 'package:control_contable/api/generated/models/document_draft_fields.dart';
import 'package:control_contable/core/forms/money.dart';
import 'package:control_contable/core/records/record_month.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/confidence_chip.dart';
import 'package:control_contable/features/ai_assist/application/ai_scan_controller.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_draft_review.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_failure_text.dart';
import 'package:control_contable/features/ai_assist/presentation/cobalto/ai_consent_cobalto.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// The AI contract has one review threshold (MODULE-aiassist §7): a value
/// is either fine ("Alta") or to check ("Baja"); there is no middle band.
const ConfidenceThresholds _thresholds = ConfidenceThresholds(
  high: lowConfidenceThreshold,
  medium: lowConfidenceThreshold,
);

/// Shown for a field the AI found but could not read.
const String _noValue = '—';

/// Escaneando (PLAN-redesign-cobalto RD-6.2): one scan in the Cobalto
/// layout, following [controller]: the notice, the reading progress on the
/// hero with the quota line, then the review of what was read (each value
/// with its confidence chip, a low one flagged with the review copy), or
/// the failure with its quota, upgrade, retry and manual entry.
///
/// The extraction, its errors and every message are the AI epic's; only
/// the layout changes. Amounts are the server's centavos, formatted.
class CobaltoScanSheet extends StatelessWidget {
  /// The scan sheet of [controller].
  const new({
    required this.controller,
    required this.expectedDirection,
    required this.onAccept,
    required this.onCancelConsent,
    required this.onRetry,
    required this.onDraft,
    required this.onClose,
    required this.onUpgrade,
    super.key,
  });

  /// Key of each read-field row of the review.
  static const Key rowKey = ValueKey('ai-scan-row');

  /// The scan being shown.
  final AiScanController controller;

  /// The form the scan fills, to note a draft of the other direction.
  final DocumentDraftDirection expectedDirection;

  /// The notice is accepted.
  final VoidCallback onAccept;

  /// The notice is declined.
  final VoidCallback onCancelConsent;

  /// Retry the failed read.
  final VoidCallback onRetry;

  /// Fill the form with the read draft.
  final VoidCallback onDraft;

  /// Leave and capture by hand.
  final VoidCallback onClose;

  /// Open the plans after a spent quota.
  final VoidCallback onUpgrade;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => switch (controller.status) {
      AiScanStatus.needsConsent => CobaltoAiConsent(
        body: AppLocalizations.of(context).aiScanPrivacyBody,
        onAccept: onAccept,
        onCancel: onCancelConsent,
      ),
      AiScanStatus.loadingQuota || AiScanStatus.uploading => _Frame(
        children: [_ScanProgress(controller: controller)],
      ),
      AiScanStatus.complete when controller.result != null => _Frame(
        children: [
          _QuotaLine(
            used: controller.result!.quota.used,
            limit: controller.result!.quota.limit,
          ),
          _Review(draft: controller.result!, expected: expectedDirection),
          FilledButton(
            onPressed: onDraft,
            child: Text(AppLocalizations.of(context).aiScanUseData),
          ),
          TextButton(
            onPressed: onClose,
            child: Text(AppLocalizations.of(context).aiScanManualEntry),
          ),
        ],
      ),
      _ => _Frame(children: _failure(context)),
    },
  );

  List<Widget> _failure(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.tokens.colors;
    final quota = controller.quota;
    return [
      if (controller.failure case final failure?)
        Semantics(
          liveRegion: true,
          child: Text(
            aiScanFailureText(l10n, failure, controller.retryAfterSeconds),
            style: Theme.of(context).textTheme.bodyLarge
                ?.copyWith(color: colors.error),
          ),
        ),
      if (quota != null)
        _QuotaLine(used: quota.scans.used, limit: quota.scans.limit),
      if (quota?.upgradeRequired ?? false)
        FilledButton.tonal(
          onPressed: onUpgrade,
          child: Text(l10n.aiScanUpgrade),
        ),
      if (controller.status == AiScanStatus.failed)
        FilledButton(onPressed: onRetry, child: Text(l10n.aiScanRetry)),
      TextButton(onPressed: onClose, child: Text(l10n.aiScanManualEntry)),
    ];
  }
}

/// The sheet's title and [children], scrolling at large text.
class _Frame extends StatelessWidget {
  const new({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.sm,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
            child: Semantics(
              header: true,
              child: Text(
                AppLocalizations.of(context).aiScanAction,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
          ),
          ...children,
        ],
      ),
    ),
  );
}

/// The reading on the hero: the copy, an indeterminate bar (the API has
/// no progress) and, once known, the quota line under it.
class _ScanProgress extends StatelessWidget {
  const new({required this.controller});

  final AiScanController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final quota = controller.quota;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.sm,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.heroBg,
            borderRadius: BorderRadius.circular(tokens.radii.card),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              spacing: AppSpacing.md,
              children: [
                Icon(
                  Icons.document_scanner_outlined,
                  size: AppSpacing.xxxl,
                  color: colors.heroText,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppSpacing.sm,
                    children: [
                      Text(
                        l10n.aiScanProgress,
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(color: colors.heroText),
                      ),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(AppSpacing.xxs),
                        child: LinearProgressIndicator(
                          semanticsLabel: l10n.aiScanProgress,
                          color: colors.heroText,
                          backgroundColor: colors.heroTint,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (quota != null)
          _QuotaLine(used: quota.scans.used, limit: quota.scans.limit),
      ],
    );
  }
}

/// "Escaneos: 3/10" with the AI sparkle.
class _QuotaLine extends StatelessWidget {
  const new({required this.used, required this.limit});

  final int used;
  final int limit;

  @override
  Widget build(BuildContext context) {
    final colors = context.tokens.colors;
    final style = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: colors.muted);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
      child: Row(
        spacing: AppSpacing.xs,
        children: [
          ExcludeSemantics(
            child: Icon(
              Icons.auto_awesome,
              size: MediaQuery.textScalerOf(context).scale(AppSpacing.sm),
              color: colors.primary,
            ),
          ),
          Expanded(
            child: Text(
              AppLocalizations.of(context).aiScanQuota(used, limit),
              style: style,
            ),
          ),
        ],
      ),
    );
  }
}

/// One value the AI read: its label, the value shown and spoken, and how
/// sure the AI is.
typedef _ReadField = ({
  String label,
  String review,
  String shown,
  String spoken,
  ConfidenceLevel level,
});

/// "Factura leída. Revisa los datos…", the other-form note, the server
/// warnings and the card of read values.
class _Review extends StatelessWidget {
  const new({required this.draft, required this.expected});

  final DocumentDraft draft;
  final DocumentDraftDirection expected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final text = Theme.of(context).textTheme;
    final rows = _rows(context, draft.fields);
    final otherForm =
        draft.direction != expected &&
        draft.direction != DocumentDraftDirection.unknown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.sm,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
          child: Semantics(
            header: true,
            child: Text(l10n.aiScanReviewPrompt, style: text.titleMedium),
          ),
        ),
        if (otherForm) _Note(l10n.aiScanOtherForm),
        for (final warning in draft.warnings) _Note(warning.message),
        if (rows.isNotEmpty)
          Material(
            color: tokens.colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(tokens.radii.card),
              side: BorderSide(color: tokens.colors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, row) in rows.indexed) ...[
                  if (index > 0)
                    Divider(height: 1, color: tokens.colors.border),
                  _Row(row),
                ],
              ],
            ),
          ),
      ],
    );
  }

  /// The read values, top to bottom as on the invoice.
  static List<_ReadField> _rows(
    BuildContext context,
    DocumentDraftFields fields,
  ) {
    final l10n = AppLocalizations.of(context);
    _ReadField? text(String name, String? value, num? confidence) =>
        confidence == null
        ? null
        : _field(name, value ?? _noValue, value ?? _noValue, confidence);
    _ReadField? money(String name, int? cents, num? confidence) =>
        confidence == null
        ? null
        : _field(
            name,
            cents == null ? _noValue : formatPesos(cents),
            cents == null ? _noValue : spokenMoney(cents),
            confidence,
          );
    final day = fields.issuedOn?.value;
    final date = day == null ? null : _shortDate(context, day);
    return [
      ?text(
        l10n.aiDraftFieldIssuerName,
        fields.issuerName?.value,
        fields.issuerName?.confidence,
      ),
      ?text(
        l10n.aiDraftFieldIssuerRfc,
        fields.issuerRfc?.value,
        fields.issuerRfc?.confidence,
      ),
      ?text(l10n.aiDraftFieldDate, date, fields.issuedOn?.confidence),
      ?text(
        l10n.aiDraftFieldReceiverName,
        fields.receiverName?.value,
        fields.receiverName?.confidence,
      ),
      ?text(
        l10n.aiDraftFieldReceiverRfc,
        fields.receiverRfc?.value,
        fields.receiverRfc?.confidence,
      ),
      ?money(
        l10n.aiDraftFieldSubtotal,
        fields.subtotalCents?.value,
        fields.subtotalCents?.confidence,
      ),
      ?money(
        l10n.aiDraftFieldIva,
        fields.ivaCents?.value,
        fields.ivaCents?.confidence,
      ),
      ?money(
        l10n.aiDraftFieldIsrWithheld,
        fields.isrWithheldCents?.value,
        fields.isrWithheldCents?.confidence,
      ),
      ?money(
        l10n.aiDraftFieldIvaWithheld,
        fields.ivaWithheldCents?.value,
        fields.ivaWithheldCents?.confidence,
      ),
      ?money(
        l10n.aiDraftFieldTotal,
        fields.totalCents?.value,
        fields.totalCents?.confidence,
      ),
      ?text(
        l10n.aiDraftFieldPaymentMethod,
        fields.paymentMethod?.value,
        fields.paymentMethod?.confidence,
      ),
      ?text(
        l10n.aiDraftFieldCfdiUuid,
        fields.cfdiUuid?.value,
        fields.cfdiUuid?.confidence,
      ),
    ];
  }

  static _ReadField _field(
    String name,
    String shown,
    String spoken,
    num confidence,
  ) => (
    label: _capitalized(name),
    review: name,
    shown: shown,
    spoken: spoken,
    level: ConfidenceLevel.fromScore(confidence.toDouble(), _thresholds),
  );

  /// The review copy names fields in lower case ("fecha"); a row label
  /// starts with a capital ("Fecha").
  static String _capitalized(String name) =>
      name.isEmpty ? name : name[0].toUpperCase() + name.substring(1);

  /// es-MX short date with its year ("9 dic 2026").
  static String _shortDate(BuildContext context, String day) {
    final date = parseBusinessDate(day);
    return '${MaterialLocalizations.of(context).formatShortMonthDay(date)} '
        '${date.year}';
  }
}

/// A note above the card: the other-form hint or a server warning.
class _Note extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
    child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
  );
}

/// One read value: label, value and chip on a line (wrapping at large
/// text), a low one tinted with the review copy; read as one phrase.
class _Row extends StatelessWidget {
  const new(this.field);

  final _ReadField field;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.tokens.colors;
    final text = Theme.of(context).textTheme;
    final low = field.level == ConfidenceLevel.low;
    final review = l10n.aiDraftReviewField(field.review);
    final chipSpoken = switch (field.level) {
      ConfidenceLevel.high => l10n.cobaltoConfidenceHighSpoken,
      ConfidenceLevel.medium => l10n.cobaltoConfidenceMediumSpoken,
      ConfidenceLevel.low => l10n.cobaltoConfidenceLowSpoken,
    };
    return Semantics(
      key: CobaltoScanSheet.rowKey,
      container: true,
      label: [
        '${field.label}: ${field.spoken}',
        chipSpoken,
        if (low) review,
      ].join('. '),
      excludeSemantics: true,
      child: ColoredBox(
        color: low ? colors.legendBg : Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.xxs,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xxs,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(
                    field.label,
                    style: text.bodyMedium?.copyWith(color: colors.muted),
                  ),
                  Wrap(
                    spacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(field.shown, style: text.bodyLarge),
                      CobaltoConfidenceChip(level: field.level),
                    ],
                  ),
                ],
              ),
              if (low)
                Text(
                  review,
                  style: text.bodyMedium?.copyWith(color: colors.legendText),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
