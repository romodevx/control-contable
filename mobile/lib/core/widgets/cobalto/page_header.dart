import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Most of the header row a trailing action takes before it wraps.
const double _maxTrailingShare = 0.4;

/// Where a [CobaltoPageHeader]'s round control sits and what it does.
enum CobaltoHeaderAction {
  /// A close cross at the end (a capture form: AgregarIngreso, Capturar).
  close,

  /// A back chevron at the start (a record detail: DetalleGasto).
  back,
}

/// The header of a Cobalto page pushed over the shell
/// (PLAN-redesign-cobalto RD-5): the page [title] in the display face,
/// announced as a heading, and one 44 pt named round control that runs
/// [onAction] (a form's guarded leave, a detail's pop).
///
/// An optional [subtitle] (DetalleEstimado "Diciembre 2026 · Régimen
/// 612") sits under the title, and an optional [trailing] action ("Tus
/// datos") at the end. The title wraps at large text scales instead of
/// clipping.
class CobaltoPageHeader extends StatelessWidget {
  /// A header reading [title] with the [action] control.
  const new({
    required this.title,
    required this.onAction,
    this.action = CobaltoHeaderAction.close,
    this.subtitle,
    this.trailing,
    super.key,
  });

  /// The page's name.
  final String title;

  /// What the page is about, under the title; none when `null`.
  final String? subtitle;

  /// An action at the end of a back header; none when `null`.
  final Widget? trailing;

  /// Which control the header carries.
  final CobaltoHeaderAction action;

  /// What the control does.
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final subtitle = this.subtitle;
    final heading = Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            container: subtitle != null,
            // Artboards with a subtitle (DetalleEstimado, DatosDelMes)
            // set the title smaller, so a trailing action fits beside it.
            child: Text(
              title,
              style: subtitle == null ? text.headlineMedium : text.titleLarge,
            ),
          ),
          if (subtitle != null)
            Text(
              subtitle,
              style: text.bodyMedium?.copyWith(
                color: context.tokens.colors.muted,
              ),
            ),
        ],
      ),
    );
    final control = _RoundControl(action: action, onPressed: onAction);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.sm,
        AppSpacing.xs,
        AppSpacing.sm,
        0,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          spacing: AppSpacing.xs,
          children: switch (action) {
            CobaltoHeaderAction.close => [
              const SizedBox(width: AppSpacing.xs),
              heading,
              control,
            ],
            CobaltoHeaderAction.back => [
              control,
              heading,
              if (trailing case final trailing?)
                // At large text scales the action wraps within its share
                // instead of pushing the row off the screen (RD-11.1).
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * _maxTrailingShare,
                  ),
                  child: trailing,
                ),
            ],
          },
        ),
      ),
    );
  }
}

class _RoundControl extends StatelessWidget {
  const new({required this.action, required this.onPressed});

  final CobaltoHeaderAction action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.tokens.colors;
    final isClose = action == CobaltoHeaderAction.close;
    return IconButton(
      onPressed: onPressed,
      constraints: const BoxConstraints.tightFor(
        width: AppSizes.minTarget,
        height: AppSizes.minTarget,
      ),
      style: IconButton.styleFrom(
        foregroundColor: colors.text,
        backgroundColor: isClose ? colors.surface : null,
        side: isClose ? BorderSide(color: colors.border) : null,
        shape: const CircleBorder(),
      ),
      icon: Icon(
        isClose ? Icons.close : Icons.chevron_left,
        semanticLabel: isClose ? l10n.cobaltoClose : l10n.cobaltoBack,
      ),
    );
  }
}
