import 'dart:async';
import 'dart:io';

import 'package:control_contable/api/generated/models/ai_quota.dart';
import 'package:control_contable/api/generated/models/document_draft.dart';
import 'package:control_contable/api/generated/models/document_draft_direction.dart';
import 'package:control_contable/core/access/paywall_sheet.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/core/widgets/cobalto/redesign_switch.dart';
import 'package:control_contable/features/ai_assist/application/ai_scan_controller.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_failure_text.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_privacy_link.dart';
import 'package:control_contable/features/ai_assist/presentation/cobalto/ai_scan_sheet_cobalto.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

/// Flag-gated capture action for a photo or CFDI document.
class AiScanAction extends ConsumerStatefulWidget {
  /// Creates the flag-gated scan entry for an editable record form.
  const new({
    required this.taxpayerId,
    required this.direction,
    required this.onDraft,
    super.key,
  });

  /// Taxpayer that owns the expense or income form.
  final String taxpayerId;

  /// Form type used to explain when a draft suggests the other direction.
  final DocumentDraftDirection direction;

  /// Applies a returned draft to the existing editable form.
  final ValueChanged<DocumentDraft> onDraft;

  @override
  ConsumerState<AiScanAction> createState() => _AiScanActionState();
}

class _AiScanActionState extends ConsumerState<AiScanAction> {
  late final AiScanController _controller;
  bool _sendingDraft = false;

  /// Whether the Cobalto redesign was on at the last build: the sheets
  /// follow the page's look.
  bool _cobalto = false;

  @override
  void initState() {
    super.initState();
    // Created eagerly: a lazy field would first touch `ref` in dispose().
    _controller = AiScanController(
      repository: ref.read(aiAssistRepositoryProvider),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _openSources() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => _SourceSheet(
        onCamera: () {
          Navigator.of(sheetContext).pop();
          unawaited(_pickImage(ImageSource.camera));
        },
        onGallery: () {
          Navigator.of(sheetContext).pop();
          unawaited(_pickImage(ImageSource.gallery));
        },
        onFile: () {
          Navigator.of(sheetContext).pop();
          unawaited(_pickDocument());
        },
      ),
    );
  }

  Future<void> _pickImage(ImageSource source) async {
    final image = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1568,
      maxHeight: 1568,
      imageQuality: 85,
    );
    if (image == null || !mounted) return;
    await _scan(File(image.path), 'jpg');
  }

  Future<void> _pickDocument() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'xml'],
    );
    if (picked == null) return;
    final path = picked.path;
    if (path == null || !mounted) return;
    final extension = picked.extension?.toLowerCase() ?? '';
    await _scan(File(path), extension);
  }

  Future<void> _scan(File file, String extension) async {
    _sendingDraft = false;
    final scan = _controller.scan(
      file: file,
      extension: extension,
      taxpayerId: widget.taxpayerId,
    );
    if (!mounted) return;
    await _showScanState();
    await scan;
  }

  Future<void> _showScanState() async {
    final cobalto = _cobalto;
    await showModalBottomSheet<void>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      // The Cobalto review lists every read value: it may take the screen.
      isScrollControlled: cobalto,
      builder: (context) => cobalto
          ? CobaltoScanSheet(
              controller: _controller,
              expectedDirection: widget.direction,
              onAccept: () => unawaited(_controller.acceptConsentAndContinue()),
              onCancelConsent: () {
                _controller.cancelConsent();
                Navigator.of(context).pop();
              },
              onRetry: () => unawaited(_controller.retry()),
              onDraft: () => _useDraft(context),
              onClose: () => Navigator.of(context).pop(),
              onUpgrade: () => unawaited(_showUpgrade(context)),
            )
          : ListenableBuilder(
              listenable: _controller,
              builder: (context, _) => _ScanStateSheet(
                controller: _controller,
                expectedDirection: widget.direction,
                onAccept: () async {
                  await _controller.acceptConsentAndContinue();
                },
                onCancelConsent: _controller.cancelConsent,
                onRetry: _controller.retry,
                onDraft: () => _useDraft(context),
              ),
            ),
    );
  }

  /// Closes the sheet and hands the read draft to the form, once.
  void _useDraft(BuildContext sheetContext) {
    final draft = _controller.result;
    if (draft == null || _sendingDraft) return;
    _sendingDraft = true;
    Navigator.of(sheetContext).pop();
    widget.onDraft(draft);
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.useFlag(AppModule.aiAssist)) return const SizedBox.shrink();
    _cobalto = watchRedesign(ref);
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => OutlinedButton.icon(
        onPressed: _controller.status == AiScanStatus.uploading
            ? null
            : _openSources,
        icon: const Icon(Icons.document_scanner_outlined),
        label: Text(AppLocalizations.of(context).aiScanAction),
      ),
    );
  }
}

class _SourceSheet extends ConsumerStatefulWidget {
  const new({
    required this.onCamera,
    required this.onGallery,
    required this.onFile,
  });

  final VoidCallback onCamera;
  final VoidCallback onGallery;
  final VoidCallback onFile;

  @override
  ConsumerState<_SourceSheet> createState() => _SourceSheetState();
}

class _SourceSheetState extends ConsumerState<_SourceSheet> {
  late final Future<AiQuota> _quota;

  @override
  void initState() {
    super.initState();
    _quota = ref.read(aiAssistRepositoryProvider).getQuota();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.aiScanAction,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            FutureBuilder(
              future: _quota,
              builder: (context, snapshot) {
                final scans = snapshot.data?.scans;
                if (scans == null) return const SizedBox(height: 8);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(l10n.aiScanQuota(scans.used, scans.limit)),
                );
              },
            ),
            OutlinedButton(
              onPressed: widget.onCamera,
              child: Text(l10n.aiScanTakePhoto),
            ),
            OutlinedButton(
              onPressed: widget.onGallery,
              child: Text(l10n.aiScanChoosePhoto),
            ),
            OutlinedButton(
              onPressed: widget.onFile,
              child: Text(l10n.aiScanChooseFile),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScanStateSheet extends ConsumerWidget {
  const new({
    required this.controller,
    required this.expectedDirection,
    required this.onAccept,
    required this.onCancelConsent,
    required this.onRetry,
    required this.onDraft,
  });

  final AiScanController controller;
  final DocumentDraftDirection expectedDirection;
  final VoidCallback onAccept;
  final VoidCallback onCancelConsent;
  final VoidCallback onRetry;
  final VoidCallback onDraft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = controller.status;
    final l10n = AppLocalizations.of(context);
    if (state == AiScanStatus.needsConsent) {
      // Scrollable: the notice must stay readable at 200 % text scale.
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.aiScanPrivacyTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Text(l10n.aiScanPrivacyBody),
              TextButton(
                onPressed: () => unawaited(openAiPrivacyNotice(context, ref)),
                child: Text(l10n.aiScanReadPrivacy),
              ),
              FilledButton(onPressed: onAccept, child: Text(l10n.aiScanAccept)),
              TextButton(
                onPressed: () {
                  onCancelConsent();
                  Navigator.of(context).pop();
                },
                child: Text(l10n.aiScanCancel),
              ),
            ],
          ),
        ),
      );
    }
    if (state == AiScanStatus.loadingQuota || state == AiScanStatus.uploading) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(semanticsLabel: l10n.aiScanProgress),
              const SizedBox(height: 16),
              Text(l10n.aiScanProgress),
            ],
          ),
        ),
      );
    }
    if (state == AiScanStatus.complete && controller.result != null) {
      final draft = controller.result!;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.aiScanReviewPrompt),
              if (draft.direction != expectedDirection &&
                  draft.direction != DocumentDraftDirection.unknown)
                Text(l10n.aiScanOtherForm),
              if (draft.warnings.isNotEmpty)
                for (final warning in draft.warnings) Text(warning.message),
              FilledButton(onPressed: onDraft, child: Text(l10n.aiScanUseData)),
            ],
          ),
        ),
      );
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (controller.failure case final failure?)
              Text(
                aiScanFailureText(l10n, failure, controller.retryAfterSeconds),
              ),
            if (controller.quota case final quota?)
              Text(l10n.aiScanQuota(quota.scans.used, quota.scans.limit)),
            if (controller.quota?.upgradeRequired == true)
              FilledButton.tonal(
                onPressed: () => _showUpgrade(context),
                child: Text(l10n.aiScanUpgrade),
              ),
            if (state == AiScanStatus.failed)
              FilledButton(onPressed: onRetry, child: Text(l10n.aiScanRetry)),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.aiScanManualEntry),
            ),
          ],
        ),
      ),
    );
  }
}

/// The plans after a spent scan quota.
Future<void> _showUpgrade(BuildContext context) => showPaywallSheet(
  context,
  title: AppLocalizations.of(context).onboardingPaywallTitle,
  body: AppLocalizations.of(context).paywallWriteBody,
);
