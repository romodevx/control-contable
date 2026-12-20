import 'dart:async';

import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/core/forms/app_form.dart';
import 'package:control_contable/core/forms/app_text_field.dart';
import 'package:control_contable/core/forms/form_notice.dart';
import 'package:control_contable/core/forms/typed_fields.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/core/router/back_navigation.dart';
import 'package:control_contable/core/widgets/cobalto/form_card.dart';
import 'package:control_contable/core/widgets/cobalto/page_header.dart';
import 'package:control_contable/core/widgets/cobalto/redesign_switch.dart';
import 'package:control_contable/features/auth/application/legal_documents.dart';
import 'package:control_contable/features/auth/application/pending_sign_up.dart';
import 'package:control_contable/features/auth/auth_routes.dart';
import 'package:control_contable/features/auth/data/auth_repository.dart';
import 'package:control_contable/features/auth/presentation/auth_copy.dart';
import 'package:control_contable/features/auth/presentation/consents_section.dart';
import 'package:control_contable/features/auth/presentation/register_fields.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Sign-up (US-A1a): name (optional), email, password and the two required
/// consents, on its own screen (≤ 4 fields; ui-forms-and-modals.md). On
/// the server's generic 202 it opens the code screen; the answer is the
/// same whether or not the address already has an account.
///
/// With `module_redesign_cobalto` on it is the Cobalto Registro artboard
/// (RD-10.1): a Cobalto header whose back control returns to the login,
/// the three fields on one card, then the very same [ConsentsSection]
/// (same texts, document versions and required checks).
class RegisterScreen extends ConsumerStatefulWidget {
  /// Creates the screen.
  const new({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  RegisterFields? _fields;
  String? _notice;

  RegisterFields get fields => _fields!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Labels and validators need the localized copy, not there in initState.
    _fields ??= RegisterFields(AppLocalizations.of(context));
  }

  @override
  void dispose() {
    _fields?.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    final l10n = AppLocalizations.of(context);
    final documents = ref.read(legalDocumentsProvider).value;
    if (documents == null) return _showNotice(l10n.authDocumentsNotLoaded);
    _showNotice(null);
    try {
      await ref
          .read(authRepositoryProvider)
          .register(fields.request(documents));
    } on ApiValidationFailure catch (failure) {
      final rejected = fields.showRejected(failure.details);
      if (rejected.staleDocuments) ref.invalidate(legalDocumentsProvider);
      if (rejected.unmatched) _showNotice(l10n.authFormRejected);
      return;
    } on ApiFailure catch (failure) {
      return _showNotice(describeAuthFailure(failure, l10n));
    }
    if (!mounted) return;
    final pending = ref.read(pendingSignUpProvider.notifier)
      ..start(fields.draft());
    // The draft is now the only holder of the password, so its idle
    // timeout and clear() really forget it (this form stays underneath).
    fields.password.text.clear();
    unawaited(_openCodeStep(pending));
  }

  /// Opens the code screen; once it closes (success or back) the draft,
  /// password included, is forgotten.
  Future<void> _openCodeStep(PendingSignUp pending) async {
    await context.push<void>(AuthRoutes.verifyEmail);
    pending.clear();
  }

  void _showNotice(String? message) {
    if (mounted) setState(() => _notice = message);
  }

  List<Widget> _credentialFields(AppLocalizations l10n) => [
    AppTextField(
      field: fields.name,
      keyboardType: TextInputType.name,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.name],
    ),
    AppTextField(
      field: fields.email,
      keyboardType: TextInputType.emailAddress,
      textInputAction: TextInputAction.next,
      autofillHints: const [AutofillHints.email],
    ),
    AppPasswordField(
      field: fields.password,
      textInputAction: TextInputAction.done,
      autofillHints: const [AutofillHints.newPassword],
      helperText: l10n.authPasswordHelp,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final notice = _notice;
    final isCobalto = watchRedesign(ref);
    final form = AutofillGroup(
      child: AppForm(
        controller: fields.form,
        onSave: _register,
        primaryLabel: l10n.authRegisterSubmit,
        children: [
          Text(
            l10n.authRegisterIntro,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (notice != null) FormNotice(message: notice),
          if (isCobalto)
            CobaltoFormCard(
              title: l10n.cobaltoRegisterCard,
              children: _credentialFields(l10n),
            )
          else
            ..._credentialFields(l10n),
          ConsentsSection(privacy: fields.privacy, terms: fields.terms),
        ],
      ),
    );
    if (!isCobalto) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.authRegisterTitle)),
        body: form,
      );
    }
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            CobaltoPageHeader(
              title: l10n.cobaltoRegisterTitle,
              // Owner product copy (RD-10 follow-up), with M7 only.
              subtitle: ref.useFlag(AppModule.subscriptions)
                  ? l10n.registerTrialNote
                  : null,
              action: CobaltoHeaderAction.back,
              onAction: () => popOrGo(context, fallback: AuthRoutes.login),
            ),
            Expanded(child: form),
          ],
        ),
      ),
    );
  }
}
