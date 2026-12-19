import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:flutter/material.dart';

/// A tab with nothing to show yet: its [title] and a [message].
class TabMessage extends StatelessWidget {
  /// Creates the tab body.
  const new({
    required this.title,
    required this.message,
    this.actions,
    super.key,
  });

  /// The tab's name, in the app bar.
  final String title;

  /// Why there is nothing here.
  final String message;

  /// App bar actions.
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title), actions: actions),
    body: Padding(
      padding: const EdgeInsets.all(AppSpacing.gutter),
      child: Text(message, style: Theme.of(context).textTheme.bodyLarge),
    ),
  );
}
