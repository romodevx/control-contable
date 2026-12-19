import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/features/auth/presentation/sign_out_button.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Ajustes' *Cerrar sesión* ([SignOutAction]): a full-width outlined
/// button in the danger color, disabled while signing out. No
/// confirmation: signing out is reversible.
class SettingsSignOutRow extends StatelessWidget {
  /// Creates the button.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final danger = Theme.of(context).colorScheme.error;
    return SignOutAction(
      builder: (context, {required isSigningOut, required signOut}) =>
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: danger,
              side: BorderSide(color: danger),
              minimumSize: const Size.fromHeight(AppSizes.control),
            ),
            onPressed: isSigningOut ? null : signOut,
            icon: const Icon(Icons.logout),
            label: Text(AppLocalizations.of(context).authSignOut),
          ),
    );
  }
}
