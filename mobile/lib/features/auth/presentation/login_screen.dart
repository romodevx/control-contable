import 'package:control_contable/core/forms/app_form.dart';
import 'package:control_contable/core/forms/app_text_field.dart';
import 'package:control_contable/core/forms/form_notice.dart';
import 'package:control_contable/core/forms/typed_fields.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/core/session/session.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/time/clock.dart';
import 'package:control_contable/core/time/countdown.dart';
import 'package:control_contable/core/widgets/cobalto/redesign_switch.dart';
import 'package:control_contable/features/auth/auth_routes.dart';
import 'package:control_contable/features/auth/data/auth_repository.dart';
import 'package:control_contable/features/auth/presentation/auth_copy.dart';
import 'package:control_contable/features/auth/presentation/login_fields.dart';
import 'package:control_contable/features/auth/presentation/retry_wait.dart';
import 'package:control_contable/features/auth/presentation/session_wipe_notice.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Login (US-A2a): email and password on their own screen (2 fields; house
/// UI rules). Bad credentials read as one generic message, whatever the
/// cause (no account enumeration). Too many failures (`429`) count the
/// `Retry-After` down; a tap during the wait sends nothing (it would only
/// spend the network's login budget) and announces how long is left. On
/// success the session starts and the router's guard takes the user where
/// they were going.
///
/// With `module_redesign_cobalto` on it is the Cobalto Login artboard
/// (RD-10.1): the brand and a heading over the same fields, no app bar.
/// Social sign-in and "¿Olvidaste tu contraseña?" are not offered (MVP
/// auth is email-only; password reset is not built). The flag is read
/// signed out: `GET /v1/flags` is public, and the router holds this
/// screen on the splash until the first answer (fail-closed), so the old
/// look never flashes before the new one.
class LoginScreen extends ConsumerStatefulWidget {
  /// Creates the screen.
  const new({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  LoginFields? _fields;
  late final Countdown _retryWait = Countdown(ref.read(clockProvider));
  String? _notice;

  LoginFields get fields => _fields!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Labels and validators need the localized copy, not there in initState.
    _fields ??= LoginFields(AppLocalizations.of(context));
  }

  @override
  void dispose() {
    _retryWait.dispose();
    _fields?.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_retryWait.isRunning) return announceRetryWait(context, _retryWait);
    final l10n = AppLocalizations.of(context);
    _showNotice(null);
    try {
      final session = await ref
          .read(authRepositoryProvider)
          .login(email: fields.email.value, password: fields.password.value);
      // Lets the password manager offer to save the credentials.
      TextInput.finishAutofillContext();
      await ref.read(sessionProvider).start(session.tokens);
    } on ApiUnauthorized {
      _showNotice(l10n.authLoginRejected);
    } on ApiRateLimited catch (failure) {
      if (failure.retryAfter case final wait?) _retryWait.run(wait);
      _showNotice(describeAuthFailure(failure, l10n));
    } on ApiFailure catch (failure) {
      _showNotice(describeAuthFailure(failure, l10n));
    }
  }

  void _showNotice(String? message) {
    if (mounted) setState(() => _notice = message);
  }

  /// The form's rows, the same in both looks.
  List<Widget> _fieldRows() {
    final notice = _notice;
    return [
      if (notice != null) FormNotice(message: notice),
      RetryWait(countdown: _retryWait),
      AppTextField(
        field: fields.email,
        keyboardType: TextInputType.emailAddress,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.email],
      ),
      AppPasswordField(
        field: fields.password,
        textInputAction: TextInputAction.done,
        autofillHints: const [AutofillHints.password],
      ),
      const _CreateAccountLink(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isCobalto = watchRedesign(ref);
    final form = AppForm(
      controller: fields.form,
      onSave: _login,
      primaryLabel: l10n.authLoginSubmit,
      children: [
        if (isCobalto) const _CobaltoBrand(),
        ..._fieldRows(),
        if (isCobalto) const _EncryptedNote(),
      ],
    );
    if (!isCobalto) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.authLoginTitle)),
        body: AutofillGroup(child: _WithWipeNotice(form: form)),
      );
    }
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: AutofillGroup(child: _WithWipeNotice(form: form)),
      ),
    );
  }
}

/// The Cobalto Login top: the app's name and tagline, then the form's
/// heading.
class _CobaltoBrand extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final colors = context.tokens.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.lg),
        Text(
          l10n.appTitle,
          style: text.headlineMedium?.copyWith(color: colors.primary),
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          l10n.cobaltoLoginTagline,
          style: text.bodyMedium?.copyWith(color: colors.muted),
        ),
        const SizedBox(height: AppSpacing.xl),
        Semantics(
          header: true,
          child: Text(l10n.cobaltoLoginHeading, style: text.titleLarge),
        ),
      ],
    );
  }
}

/// "Tu información viaja cifrada": the API is reached over TLS only.
/// Staging and prod (store) builds refuse a non-HTTPS API_BASE_URL at boot
/// (`AppConfig._parse`, pinned by `test/core/config/app_config_test.dart`);
/// only the local dev flavor may talk plain HTTP.
class _EncryptedNote extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final colors = context.tokens.colors;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: AppSpacing.xs,
      children: [
        Icon(Icons.lock_outline, size: AppSpacing.md, color: colors.muted),
        Flexible(
          child: Text(
            AppLocalizations.of(context).cobaltoLoginEncrypted,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.muted),
          ),
        ),
      ],
    );
  }
}

/// [form] under the warning that the last sign-out left a token behind.
class _WithWipeNotice extends StatelessWidget {
  const new({required this.form});

  final Widget form;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const SessionWipeNotice(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          AppSpacing.gutter,
          AppSpacing.gutter,
          0,
        ),
      ),
      Expanded(child: form),
    ],
  );
}

class _CreateAccountLink extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.xs,
      children: [
        Text(
          l10n.authLoginNoAccount,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        TextButton(
          onPressed: () => context.push<void>(AuthRoutes.register),
          child: Text(l10n.authRegisterTitle),
        ),
      ],
    );
  }
}
