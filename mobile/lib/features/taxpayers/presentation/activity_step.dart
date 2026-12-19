import 'dart:async';

import 'package:control_contable/api/generated/models/economic_activity_suggestion.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/core/forms/app_form.dart';
import 'package:control_contable/core/forms/app_text_field.dart';
import 'package:control_contable/core/forms/field_controller.dart';
import 'package:control_contable/core/forms/field_error.dart';
import 'package:control_contable/core/forms/form_controller.dart';
import 'package:control_contable/core/forms/form_notice.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/ai_badge.dart';
import 'package:control_contable/core/widgets/cobalto/form_card.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:control_contable/features/ai_assist/presentation/cobalto/ai_consent_cobalto.dart';
import 'package:control_contable/features/taxpayers/application/activity_suggestion.dart';
import 'package:control_contable/features/taxpayers/application/activity_timer.dart';
import 'package:control_contable/features/taxpayers/application/client_id.dart';
import 'package:control_contable/features/taxpayers/application/onboarding_flow.dart';
import 'package:control_contable/features/taxpayers/data/economic_activity_repository.dart';
import 'package:control_contable/features/taxpayers/domain/activity_text.dart';
import 'package:control_contable/features/taxpayers/domain/chosen_activity.dart';
import 'package:control_contable/features/taxpayers/presentation/activity_copy.dart';
import 'package:control_contable/features/taxpayers/presentation/activity_facts.dart';
import 'package:control_contable/features/taxpayers/presentation/activity_picker.dart';
import 'package:control_contable/features/taxpayers/presentation/onboarding_copy.dart';
import 'package:control_contable/features/taxpayers/presentation/step_header.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Lines the description wraps on before it scrolls.
const int _descriptionLines = 3;

/// Line breaks and separators typed or pasted into the description become
/// a space: it is sent on one line (the server answers `400` to them).
final RegExp _lineBreaks = RegExp('[\r\n\u2028\u2029]');

/// The Giro step "¿A qué te dedicas?" (PLAN-redesign-cobalto RD-10.3, wired
/// by LG-2.5), offered only with `module_activity` and the Cobalto redesign
/// on. The user picks their SAT activity from the catalog picker, or, with
/// `module_aiassist` on, describes it on one line and taps "Sugerir con IA"
/// (after the AI notice, when not yet accepted) to get 1–3 suggestion chips.
/// The chosen activity's short label is confirmed in place.
///
/// Only the code and the label go with the create; the description is
/// never sent with the taxpayer (ADR-0017, D1). Optional: "Siguiente" with
/// nothing chosen, or "Omitir por ahora".
class ActivityStep extends ConsumerStatefulWidget {
  /// The step of [flow].
  const new({required this.flow, super.key});

  /// The onboarding.
  final OnboardingFlow flow;

  @override
  ConsumerState<ActivityStep> createState() => _ActivityStepState();
}

class _ActivityStepState extends ConsumerState<ActivityStep> {
  // Neither field is marked: the step is optional, and the label is
  // required only once an activity is chosen (checked in [_save]).
  final AppFormController _form = AppFormController(
    marks: RequirementMark.requiredFields,
  );
  late final AppFieldController _description;
  late final AppFieldController _label;
  bool _fieldsReady = false;
  late final ActivitySuggestionController _suggestion;
  late ChosenActivity? _chosen = _flow.chosenActivity;
  bool _consentOpen = false;

  OnboardingFlow get _flow => widget.flow;

  @override
  void initState() {
    super.initState();
    _suggestion = ActivitySuggestionController(
      repository: ref.read(economicActivityRepositoryProvider),
      ai: ref.read(aiAssistRepositoryProvider),
      newId: ref.read(clientIdProvider),
      startTimer: ref.read(activityTimerProvider),
    )..addListener(_onSuggestionStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_fieldsReady) return;
    _fieldsReady = true;
    // The labels need the localized copy (not in initState).
    final l10n = AppLocalizations.of(context);
    _description = _form.textField(
      label: l10n.cobaltoActivityLabel,
      isRequired: false,
      initialText: _flow.activityDescription,
    )..text.addListener(_rememberDescription);
    _label = _form.textField(
      label: l10n.activityLabelField,
      isRequired: false,
      initialText: _chosen?.label ?? '',
      // Checked only while an activity is chosen (the field shows then).
      validator: (value) =>
          _chosen == null ? null : checkActivityLabel(value, l10n),
    )..text.addListener(_rememberLabel);
  }

  void _rememberDescription() =>
      _flow.activityDescription = _description.text.text;

  /// Keeps the label as typed (no rebuild): going back keeps it.
  void _rememberLabel() =>
      _flow.chosenActivity = _chosen?.withLabel(_label.text.text);

  Future<void> _save() async {
    if (_chosen != null && singleLine(_label.value).isEmpty) {
      return _form.showServerErrors({_label: const MissingValue()});
    }
    _flow.submitActivity(_chosen?.withLabel(_label.value));
  }

  void _choose(ChosenActivity chosen) {
    setState(() => _chosen = chosen);
    _label.text.text = chosen.label;
    _flow.chosenActivity = chosen;
  }

  void _chooseSuggestion(EconomicActivitySuggestion suggestion) => _choose(
    ChosenActivity(
      code: suggestion.code,
      satDescription: suggestion.satDescription,
      label: defaultActivityLabel(suggestion.label),
    ),
  );

  Future<void> _browse() async {
    final picked = await showActivityPicker(context);
    if (picked == null || !mounted) return;
    _choose(
      ChosenActivity(
        code: picked.code,
        satDescription: picked.description,
        label: defaultActivityLabel(picked.description),
      ),
    );
  }

  void _suggest() => unawaited(_suggestion.suggest(_description.text.text));

  void _onSuggestionStatus() {
    if (_consentOpen || !mounted) return;
    if (_suggestion.status != ActivitySuggestionStatus.needsConsent) return;
    unawaited(_showConsent());
  }

  Future<void> _showConsent() async {
    _consentOpen = true;
    var accepted = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => CobaltoAiConsent(
        body: AppLocalizations.of(sheetContext).aiActivityPrivacyBody,
        onAccept: () {
          accepted = true;
          Navigator.of(sheetContext).pop();
        },
        onCancel: () => Navigator.of(sheetContext).pop(),
      ),
    );
    _consentOpen = false;
    if (!mounted) return;
    if (accepted) {
      unawaited(_suggestion.acceptConsentAndContinue());
    } else {
      _suggestion.cancelConsent();
    }
  }

  @override
  void dispose() {
    _suggestion
      ..removeListener(_onSuggestionStatus)
      ..dispose();
    _form.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final aiEnabled = ref.useFlag(AppModule.aiAssist);
    final muted = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: context.tokens.colors.muted);
    final notice = _flow.notice;
    return AppForm(
      controller: _form,
      onSave: _save,
      primaryLabel: l10n.onboardingNext,
      children: [
        StepHeader(
          flow: _flow,
          title: l10n.cobaltoActivityTitle,
          intro: aiEnabled
              ? l10n.cobaltoActivityIntro
              : l10n.cobaltoActivityIntroCatalog,
        ),
        if (notice != null) FormNotice(message: describeNotice(notice, l10n)),
        if (aiEnabled) ...[
          // Wraps on up to three lines but holds one: no newline key, and a
          // pasted line break becomes a space (a one-line field would
          // drop it and glue the words).
          AppTextField(
            field: _description,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.done,
            maxLines: _descriptionLines,
            autofillHints: const [],
            textCapitalization: TextCapitalization.sentences,
            helperText: l10n.cobaltoActivityHelp,
            inputFormatters: [
              FilteringTextInputFormatter.deny(
                _lineBreaks,
                replacementString: ' ',
              ),
              LengthLimitingTextInputFormatter(activityDescriptionMaxLength),
            ],
          ),
          ListenableBuilder(
            listenable: _suggestion,
            builder: (context, _) => _SuggestionArea(
              controller: _suggestion,
              chosenCode: _chosen?.code,
              onSuggest: _suggest,
              onChoose: _chooseSuggestion,
            ),
          ),
        ],
        if (_chosen case final chosen?)
          CobaltoFormCard(
            key: const ValueKey('activity-chosen'),
            title: l10n.activityChosenTitle,
            children: [
              ActivityFacts(
                description: chosen.satDescription,
                code: chosen.code,
              ),
              AppTextField(
                field: _label,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.done,
                autofillHints: const [],
                textCapitalization: TextCapitalization.sentences,
                helperText: l10n.activityLabelHelp,
                inputFormatters: [
                  FilteringTextInputFormatter.deny(
                    _lineBreaks,
                    replacementString: ' ',
                  ),
                ],
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => unawaited(_browse()),
                  child: Text(l10n.activityChooseOther),
                ),
              ),
            ],
          )
        else
          OutlinedButton.icon(
            key: const ValueKey('activity-browse'),
            onPressed: () => unawaited(_browse()),
            icon: const Icon(Icons.search),
            label: Text(l10n.activityBrowse),
          ),
        Text(l10n.activityChangeLater, style: muted),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: _flow.skipActivity,
            child: Text(l10n.cobaltoActivitySkip),
          ),
        ),
      ],
    );
  }
}

/// "Sugerir con IA", its progress or failure, and the suggestion chips.
class _SuggestionArea extends StatelessWidget {
  const new({
    required this.controller,
    required this.chosenCode,
    required this.onSuggest,
    required this.onChoose,
  });

  final ActivitySuggestionController controller;
  final String? chosenCode;
  final VoidCallback onSuggest;
  final ValueChanged<EconomicActivitySuggestion> onChoose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final busy = controller.status == ActivitySuggestionStatus.loading;
    final waiting =
        busy ||
        controller.coolingDown ||
        controller.status == ActivitySuggestionStatus.needsConsent;
    final failure = controller.failure;
    final suggestions = controller.suggestions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.sm,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.tonalIcon(
            key: const ValueKey('activity-suggest'),
            onPressed: waiting ? null : onSuggest,
            icon: const Icon(Icons.auto_awesome),
            label: Text(busy ? l10n.activitySuggesting : l10n.activitySuggest),
          ),
        ),
        if (busy) const LinearProgressIndicator(),
        if (controller.status == ActivitySuggestionStatus.failed &&
            failure != null)
          FormNotice(
            message: describeSuggestionFailure(
              failure,
              controller.retryAfter,
              l10n,
            ),
          ),
        if (suggestions.isNotEmpty)
          CobaltoFormCard(
            key: const ValueKey('activity-suggestions'),
            title: l10n.cobaltoActivityMatchesTitle,
            children: [
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: CobaltoAiBadge(),
              ),
              Text(
                l10n.activitySuggestionsHint,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: context.tokens.colors.muted),
              ),
              for (final suggestion in suggestions)
                _SuggestionChip(
                  suggestion: suggestion,
                  selected: suggestion.code == chosenCode,
                  onTap: () => onChoose(suggestion),
                ),
            ],
          ),
      ],
    );
  }
}

/// One AI suggestion: its label, the SAT description and code. A tap
/// chooses it (still to be confirmed with "Siguiente").
class _SuggestionChip extends StatelessWidget {
  const new({
    required this.suggestion,
    required this.selected,
    required this.onTap,
  });

  final EconomicActivitySuggestion suggestion;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(tokens.radii.button),
      side: BorderSide(
        color: selected ? colors.primary : colors.outline,
        width: selected ? 2 : 1,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: colors.surface,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSizes.cobaltoMinTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          suggestion.label,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        ActivityFacts(
                          description: suggestion.satDescription,
                          code: suggestion.code,
                        ),
                      ],
                    ),
                  ),
                  if (selected) Icon(Icons.check_circle, color: colors.primary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
