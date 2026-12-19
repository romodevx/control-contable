import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/initials_avatar.dart';
import 'package:control_contable/core/widgets/cobalto/text_weight.dart';
import 'package:control_contable/features/auth/application/profile.dart';
import 'package:control_contable/features/auth/auth_routes.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Ajustes' account card: the user's initials, name and email on the hero
/// color; one control that opens Mi cuenta. Until the profile loads (or
/// if it fails) it reads just "Mi cuenta".
class SettingsAccountCard extends ConsumerWidget {
  /// Creates the card.
  const new({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    await context.push<void>(AuthRoutes.profile);
    // The hub may be gone by now (a flag flip, a tab teardown): its ref too.
    if (!context.mounted) return;
    // Mi cuenta may have renamed the user.
    ref.invalidate(profileProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final text = Theme.of(context).textTheme;
    final me = ref.watch(profileProvider).value;
    final name = me?.name?.trim();
    final title = name == null || name.isEmpty ? l10n.accountTitle : name;
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: me == null
          ? l10n.accountTitle
          : l10n.cobaltoSettingsAccountLabel(title, me.email),
      onTap: () => _open(context, ref),
      child: Material(
        color: colors.heroBg,
        borderRadius: BorderRadius.circular(tokens.radii.card),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _open(context, ref),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              spacing: AppSpacing.sm,
              children: [
                CobaltoInitialsAvatar(
                  initials: initialsOf(name, fallback: me?.email ?? ''),
                  background: colors.heroText,
                  foreground: colors.heroBg,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: text.titleMedium
                            ?.weighted(FontWeight.w600, tokens.typography)
                            .copyWith(color: colors.heroText),
                      ),
                      if (me != null)
                        Text(
                          me.email,
                          style: text.bodyMedium?.copyWith(
                            color: colors.heroMuted,
                          ),
                        ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: colors.heroText),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
