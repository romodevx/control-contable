import 'dart:async';

import 'package:control_contable/features/auth/application/sign_out.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Builds a sign-out control: [isSigningOut] while one runs; [signOut]
/// starts it (ignored while one runs).
typedef SignOutWidgetBuilder = Widget Function(
  BuildContext context, {
  required bool isSigningOut,
  required VoidCallback signOut,
});

/// *Cerrar sesión*, shared by every control that offers it. Signing out is
/// reversible (sign in again), so it acts at once with no confirmation
/// (house UI rules). Repeat taps while it runs are ignored; the router then
/// shows the login form.
class SignOutAction extends ConsumerStatefulWidget {
  /// Creates the action, drawn by [builder].
  const new({required this.builder, super.key});

  /// Draws the control.
  final SignOutWidgetBuilder builder;

  @override
  ConsumerState<SignOutAction> createState() => _SignOutActionState();
}

class _SignOutActionState extends ConsumerState<SignOutAction> {
  bool _isSigningOut = false;

  Future<void> _signOut() async {
    if (_isSigningOut) return;
    setState(() => _isSigningOut = true);
    try {
      await ref.read(signOutProvider).call();
    } finally {
      if (mounted) setState(() => _isSigningOut = false);
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    isSigningOut: _isSigningOut,
    signOut: () => unawaited(_signOut()),
  );
}

/// Home's *Cerrar sesión* ([SignOutAction]).
///
/// An icon with the name as its tooltip and screen-reader label: Home's app
/// bar also holds the switcher and four icons, and a text button that grows
/// with the text size overflowed it at 200 % (iOS QA walk, WCAG 1.4.4).
class SignOutButton extends StatelessWidget {
  /// Creates the button.
  const new({super.key});

  @override
  Widget build(BuildContext context) => SignOutAction(
    builder: (context, {required isSigningOut, required signOut}) => IconButton(
      onPressed: signOut,
      tooltip: AppLocalizations.of(context).authSignOut,
      icon: const Icon(Icons.logout),
    ),
  );
}
