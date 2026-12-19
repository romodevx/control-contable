import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// A SAT activity's catalog description and its code ("Código SAT 621"),
/// under its label in the Giro step and the Ajustes "Actividad" card.
class ActivityFacts extends StatelessWidget {
  /// The facts of the activity [code] read as [description].
  const new({required this.description, required this.code, super.key});

  /// The SAT catalog description.
  final String description;

  /// The SAT catalog code.
  final String code;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(description, style: text.bodyMedium),
        Text(
          AppLocalizations.of(context).activityCode(code),
          style: text.bodySmall?.copyWith(color: context.tokens.colors.muted),
        ),
      ],
    );
  }
}
