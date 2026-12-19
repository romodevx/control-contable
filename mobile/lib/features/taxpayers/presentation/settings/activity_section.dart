import 'dart:async';

import 'package:control_contable/api/generated/models/economic_activity_selection.dart';
import 'package:control_contable/api/generated/models/taxpayer.dart';
import 'package:control_contable/core/forms/app_text_field.dart';
import 'package:control_contable/core/forms/field_controller.dart';
import 'package:control_contable/core/forms/field_error.dart';
import 'package:control_contable/core/forms/form_controller.dart';
import 'package:control_contable/core/forms/form_footer.dart';
import 'package:control_contable/core/forms/form_scope.dart';
import 'package:control_contable/core/forms/unsaved_changes.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/features/taxpayers/application/taxpayer_settings.dart';
import 'package:control_contable/features/taxpayers/domain/activity_text.dart';
import 'package:control_contable/features/taxpayers/domain/chosen_activity.dart';
import 'package:control_contable/features/taxpayers/presentation/activity_copy.dart';
import 'package:control_contable/features/taxpayers/presentation/activity_facts.dart';
import 'package:control_contable/features/taxpayers/presentation/activity_picker.dart';
import 'package:control_contable/features/taxpayers/presentation/settings/settings_feedback.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The `economic_activity` field and its sub-fields in error details.
const String _activityField = 'economic_activity';

/// The taxpayer's SAT activity in Contribuyentes (LG-2.5, Cobalto look,
/// `module_activity` on): the label, SAT description and code; "Cambiar"
/// (or "Elegir actividad") opens the catalog picker, and the pick is
/// confirmed in place with its short label before it is saved
/// (`PATCH economic_activity {code, label}`); "Quitar" clears it
/// (`PATCH economic_activity null`). A pick not yet saved joins the page's
/// unsaved-changes guard (RD-9). Archived taxpayers are read-only.
class ActivitySection extends ConsumerStatefulWidget {
  /// The activity of [taxpayer].
  const new({required this.taxpayer, super.key});

  /// The taxpayer.
  final Taxpayer taxpayer;

  @override
  ConsumerState<ActivitySection> createState() => _ActivitySectionState();
}

class _ActivitySectionState extends ConsumerState<ActivitySection> {
  AppFormController? _form;
  AppFieldController? _label;
  ChosenActivity? _pending;
  UnsavedChanges? _changes;
  bool _removing = false;

  Taxpayer get _taxpayer => widget.taxpayer;
  bool get _editable => _taxpayer.archivedAt == null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Kept for dispose, when the scope can no longer be looked up.
    _changes = UnsavedChangesScope.maybeOf(context);
  }

  /// Whether a write may start; a known read-only user gets the paywall.
  bool _canWrite() {
    if (!ref.read(taxpayerSettingsProvider).knownReadOnly) return true;
    unawaited(showPaywall(context));
    return false;
  }

  Future<void> _pick() async {
    if (!_canWrite()) return;
    final picked = await showActivityPicker(context);
    if (picked == null || !mounted) return;
    _edit(
      ChosenActivity(
        code: picked.code,
        satDescription: picked.description,
        label: defaultActivityLabel(picked.description),
      ),
    );
  }

  /// Opens (or updates) the in-place confirmation of [chosen]. The label
  /// field starts empty and is filled, so the pick counts as unsaved.
  void _edit(ChosenActivity chosen) {
    final l10n = AppLocalizations.of(context);
    var label = _label;
    if (_form == null || label == null) {
      final form = AppFormController();
      label = form.textField(
        label: l10n.activityLabelField,
        validator: (value) => checkActivityLabel(value, l10n),
      );
      _changes?.track(form);
      _form = form;
      _label = label;
    }
    label.text.text = chosen.label;
    setState(() => _pending = chosen);
  }

  void _close() {
    final form = _form;
    if (form != null) _changes?.untrack(form);
    setState(() {
      _form = null;
      _label = null;
      _pending = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => form?.dispose());
  }

  void _submit() => unawaited(_form!.submit(_save));

  Future<void> _save() async {
    final label = _label!;
    final pending = _pending!;
    final l10n = AppLocalizations.of(context);
    final error = await _write(
      pending.withLabel(label.value).selection,
      l10n.activitySettingsSaved,
    );
    if (!mounted || _label != label) return;
    if (error == null) return _close();
    _form!.showServerErrors({label: error});
  }

  Future<void> _remove() async {
    if (_removing || !_canWrite()) return;
    setState(() => _removing = true);
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final error = await _write(null, l10n.activitySettingsRemoved);
    if (mounted) setState(() => _removing = false);
    if (error case CustomFieldError(:final message)) {
      showSettingsToast(messenger, message);
    }
  }

  /// Writes [activity] (`null` clears); a success shows [confirmation].
  /// Answers the error to show, `null` when saved (or the paywall shown).
  Future<FieldError?> _write(
    EconomicActivitySelection? activity,
    String confirmation,
  ) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(taxpayerSettingsProvider)
          .run(
            WriteAccess.needsPlan,
            (repository) => repository.updateActivity(
              taxpayerId: _taxpayer.id,
              activity: activity,
            ),
          );
      if (mounted) showSettingsToast(messenger, confirmation);
      return null;
    } on ApiEntitlementRequired {
      if (mounted) unawaited(showPaywall(context));
      return null;
    } on ApiFailure catch (failure) {
      return CustomFieldError(
        _rejectsActivity(failure)
            ? l10n.activityRejected
            : settingsFailureMessage(failure, l10n),
      );
    }
  }

  static bool _rejectsActivity(ApiFailure failure) => switch (failure) {
    ApiRejected(:final details) || ApiValidationFailure(:final details) =>
      details.any((detail) => detail.field.startsWith(_activityField)),
    _ => false,
  };

  @override
  void dispose() {
    if (_form case final form?) {
      _changes?.untrack(form);
      form.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final form = _form;
    final label = _label;
    final pending = _pending;
    if (form != null && label != null && pending != null) {
      return _editor(context, form, label, pending);
    }
    return _shown(context);
  }

  Widget _shown(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final activity = _taxpayer.economicActivity;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.xs,
      children: [
        if (activity == null)
          Text(
            l10n.activitySettingsNone,
            style: text.bodyMedium?.copyWith(
              color: context.tokens.colors.muted,
            ),
          )
        else ...[
          Text(activity.label, style: text.titleMedium),
          ActivityFacts(
            description: activity.satDescription,
            code: activity.code,
          ),
        ],
        if (_editable)
          Wrap(
            spacing: AppSpacing.xs,
            children: [
              TextButton(
                onPressed: () => unawaited(_pick()),
                child: Text(
                  activity == null
                      ? l10n.activitySettingsChoose
                      : l10n.activitySettingsChange,
                ),
              ),
              if (activity != null)
                TextButton(
                  onPressed: _removing ? null : () => unawaited(_remove()),
                  child: Text(l10n.activitySettingsRemove),
                ),
            ],
          ),
      ],
    );
  }

  Widget _editor(
    BuildContext context,
    AppFormController form,
    AppFieldController label,
    ChosenActivity pending,
  ) {
    final l10n = AppLocalizations.of(context);
    return AppFormScope(
      controller: form,
      submit: _submit,
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.sm,
          children: [
            ActivityFacts(
              description: pending.satDescription,
              code: pending.code,
            ),
            AppTextField(
              field: label,
              keyboardType: TextInputType.text,
              textInputAction: TextInputAction.done,
              autofillHints: const [],
              textCapitalization: TextCapitalization.sentences,
              helperText: l10n.activityLabelHelp,
            ),
            Wrap(
              spacing: AppSpacing.xs,
              children: [
                ListenableBuilder(
                  listenable: form,
                  builder: (context, _) => FilledButton(
                    onPressed: _submit,
                    child: form.isSaving
                        ? BusyLabel(
                            label: l10n.formSave,
                            announcement: l10n.formSaving,
                          )
                        : Text(l10n.formSave),
                  ),
                ),
                TextButton(
                  onPressed: () => unawaited(_pick()),
                  child: Text(l10n.activityChooseOther),
                ),
                TextButton(onPressed: _close, child: Text(l10n.formCancel)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
