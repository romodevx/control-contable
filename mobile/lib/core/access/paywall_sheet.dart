import 'dart:async';

import 'package:control_contable/core/access/plans_location.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Opens a paywall message (`402 entitlement_required`): [title] says what
/// stopped the write, [body] what still works and the way out. Announced
/// when it opens. What is behind it (a form) keeps its data.
///
/// While `module_subscriptions` is on (and the build has Planes), *Ver
/// planes* closes it and opens Planes over the current screen; off, it
/// reads as before.
Future<void> showPaywallSheet(
  BuildContext context, {
  required String title,
  required String body,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) => _PaywallSheet(title: title, body: body),
);

class _PaywallSheet extends ConsumerStatefulWidget {
  const new({required this.title, required this.body});

  final String title;
  final String body;

  @override
  ConsumerState<_PaywallSheet> createState() => _PaywallSheetState();
}

class _PaywallSheetState extends ConsumerState<_PaywallSheet> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        SemanticsService.sendAnnouncement(
          View.of(context),
          '${widget.title}. ${widget.body}',
          Directionality.of(context),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final plans = ref.useFlag(AppModule.subscriptions)
        ? ref.watch(plansLocationProvider)
        : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        AppSpacing.gutter,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(widget.title, style: theme.textTheme.headlineSmall),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(widget.body, style: theme.textTheme.bodyMedium),
          const SizedBox(height: AppSpacing.xl),
          if (plans == null)
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.paywallClose),
            )
          else ...[
            FilledButton(
              onPressed: () => _openPlans(plans),
              child: Text(l10n.dashboardSeePlans),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.paywallClose),
            ),
          ],
        ],
      ),
    );
  }

  /// Closes the sheet and opens Planes at [location] over the screen below.
  void _openPlans(String location) {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    unawaited(router.push<void>(location));
  }
}
