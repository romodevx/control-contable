import 'dart:async';

import 'package:control_contable/core/forms/form_leave_guard.dart';
import 'package:control_contable/core/forms/unsaved_changes.dart';
import 'package:control_contable/core/router/back_navigation.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/widgets/cobalto/page_header.dart';
import 'package:control_contable/core/widgets/cobalto/redesign_switch.dart';
import 'package:control_contable/core/widgets/load_status.dart';
import 'package:control_contable/features/auth/application/profile.dart';
import 'package:control_contable/features/auth/presentation/profile_form.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// *Mi cuenta* (US-A3, US-A4): the profile (name editable, email
/// read-only), the legal documents and the account deletion.
///
/// With `module_redesign_cobalto` on it is Cobalto Perfil
/// (PLAN-redesign-cobalto RD-9.2): the same form and deletion under a
/// Cobalto header whose back control, like system back, asks before
/// dropping an unsaved name.
class ProfileScreen extends ConsumerStatefulWidget {
  /// Creates the screen.
  const new({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final UnsavedChanges _changes = UnsavedChanges();
  bool _isLeaving = false;

  Future<void> _requestLeave() async {
    if (_changes.isDirty &&
        !await confirmDiscardRecord(
          context,
          title: AppLocalizations.of(context).cobaltoDiscardChangesTitle,
        )) {
      return;
    }
    if (_isLeaving || !mounted) return;
    _isLeaving = true;
    popOrGo(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isCobalto = watchRedesign(ref);
    final body = _ProfileBody(cobalto: isCobalto);
    if (!isCobalto) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.accountTitle)),
        body: body,
      );
    }
    return FormLeaveGuard(
      onLeave: _requestLeave,
      child: UnsavedChangesScope(
        changes: _changes,
        child: Scaffold(
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                CobaltoPageHeader(
                  title: l10n.accountTitle,
                  action: CobaltoHeaderAction.back,
                  onAction: () => unawaited(_requestLeave()),
                ),
                Expanded(child: body),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileBody extends ConsumerWidget {
  const new({required this.cobalto});

  final bool cobalto;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return switch (ref.watch(profileProvider)) {
      AsyncData(:final value) => ProfileForm(
        user: value.profile,
        cobalto: cobalto,
      ),
      AsyncError() => _Padded(
        LoadFailed(
          message: l10n.accountLoadFailed,
          onRetry: () => ref.invalidate(profileProvider),
        ),
      ),
      _ => _Padded(LoadStatus(message: l10n.accountLoading, busy: true)),
    };
  }
}

class _Padded extends StatelessWidget {
  const new(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.all(AppSpacing.gutter), child: child);
}
