import 'dart:async';

import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/initials_avatar.dart';
import 'package:control_contable/core/widgets/cobalto/text_weight.dart';
import 'package:control_contable/features/taxpayers/application/active_taxpayer.dart';
import 'package:control_contable/features/taxpayers/domain/masked_rfc.dart';
import 'package:control_contable/features/taxpayers/presentation/taxpayer_switcher_sheet.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Diameter of the initials avatar (artboard Inicio).
const double _avatarSize = 40;

/// Cobalto Inicio's header (PLAN-redesign-cobalto RD-3.2): the active
/// taxpayer's initials, name and masked RFC, which open the switcher sheet
/// (the same sheet and provider as `ActiveTaxpayerSwitcher`). Shows
/// [fallback] while `module_taxpayers` is off or no taxpayer is active.
class CobaltoTaxpayerHeader extends ConsumerWidget {
  /// The header, or [fallback].
  const new({required this.fallback, super.key});

  /// Shown when there is nothing to switch.
  final Widget fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.useFlag(AppModule.taxpayers)) return fallback;
    final active = ref.watch(activeTaxpayerProvider).value;
    if (active == null) return fallback;
    final tokens = context.tokens;
    final colors = tokens.colors;
    final text = Theme.of(context).textTheme;
    void open() => unawaited(showTaxpayerSwitcher(context));
    return Align(
      alignment: AlignmentDirectional.centerStart,
      // excludeSemantics drops the InkWell's tap action, so the merged node
      // declares it again (TalkBack/VoiceOver activate through it).
      child: Semantics(
        button: true,
        label: AppLocalizations.of(context).switcherLabel(active.displayName),
        onTap: open,
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(tokens.radii.control),
          onTap: open,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: kMinInteractiveDimension,
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                0,
                AppSpacing.xxs,
                AppSpacing.xs,
                AppSpacing.xxs,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: AppSpacing.sm,
                children: [
                  CobaltoInitialsAvatar(
                    initials: initialsOf(active.displayName),
                    background: colors.heroBg,
                    foreground: colors.heroText,
                    size: _avatarSize,
                    textStyle: text.labelLarge,
                  ),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: AppSpacing.xxs,
                          children: [
                            Flexible(
                              child: Text(
                                active.displayName,
                                overflow: TextOverflow.ellipsis,
                                style: text.titleMedium?.weighted(
                                  FontWeight.w600,
                                  tokens.typography,
                                ),
                              ),
                            ),
                            Icon(Icons.expand_more, color: colors.text),
                          ],
                        ),
                        Text(
                          displayRfc(active.rfcMasked),
                          style: text.bodySmall?.copyWith(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
