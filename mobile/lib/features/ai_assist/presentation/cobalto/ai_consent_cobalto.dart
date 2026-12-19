import 'dart:async';

import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/ai_badge.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_privacy_link.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// ConsentimientoIA (PLAN-redesign-cobalto RD-6.1): the AI privacy notice
/// in the Cobalto layout. The copy is the AI epic's, word for word (title,
/// [body], link, *Aceptar y continuar*, *Cancelar*); the notice version the
/// server records is still read by the controllers, never here.
///
/// It scrolls, so the notice stays readable at 200 % text.
class CobaltoAiConsent extends ConsumerWidget {
  /// The notice with [body] (scan or advice), [onAccept] and [onCancel].
  const new({
    required this.body,
    required this.onAccept,
    required this.onCancel,
    super.key,
  });

  /// What is sent and to whom: the scan or the advice notice body.
  final String body;

  /// The user accepts the notice.
  final VoidCallback onAccept;

  /// The user declines; nothing is sent.
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final colors = context.tokens.colors;
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.lg,
          AppSpacing.xl,
          AppSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: CobaltoAiBadge(),
            ),
            const SizedBox(height: AppSpacing.sm),
            Semantics(
              header: true,
              child: Text(l10n.aiScanPrivacyTitle, style: text.headlineMedium),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(body, style: text.bodyLarge?.copyWith(color: colors.muted)),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => unawaited(openAiPrivacyNotice(context, ref)),
                icon: const Icon(Icons.shield_outlined),
                label: Text(l10n.aiScanReadPrivacy),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            FilledButton(onPressed: onAccept, child: Text(l10n.aiScanAccept)),
            const SizedBox(height: AppSpacing.xxs),
            TextButton(onPressed: onCancel, child: Text(l10n.aiScanCancel)),
          ],
        ),
      ),
    );
  }
}
