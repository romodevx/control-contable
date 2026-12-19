import 'package:control_contable/core/forms/app_form.dart';
import 'package:control_contable/core/forms/app_text_field.dart';
import 'package:control_contable/core/forms/field_controller.dart';
import 'package:control_contable/core/forms/form_controller.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/form_card.dart';
import 'package:control_contable/features/taxpayers/application/onboarding_flow.dart';
import 'package:control_contable/features/taxpayers/presentation/step_header.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Lines the description field shows before it scrolls.
const int _descriptionLines = 3;

/// The Giro step "¿A qué te dedicas?" (PLAN-redesign-cobalto RD-10.3), a
/// UI shell offered only with `module_activity` and the Cobalto redesign
/// on: a free-text description and the area where the matching SAT
/// activities will be listed. It calls no API yet (LG-2.5 wires
/// `GET /v1/economic-activities` and `POST /v1/economic-activity-suggestions`)
/// and its text is not sent with the taxpayer. Optional: "Siguiente" with
/// or without text, or "Omitir por ahora".
class ActivityStep extends StatefulWidget {
  /// The step of [flow].
  const new({required this.flow, super.key});

  /// The onboarding.
  final OnboardingFlow flow;

  @override
  State<ActivityStep> createState() => _ActivityStepState();
}

class _ActivityStepState extends State<ActivityStep> {
  final AppFormController _form = AppFormController();
  AppFieldController? _descriptionField;

  OnboardingFlow get _flow => widget.flow;
  AppFieldController get _description => _descriptionField!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_descriptionField != null) return;
    // The label needs the localized copy (not in initState).
    final l10n = AppLocalizations.of(context);
    _descriptionField = _form.textField(
      label: l10n.cobaltoActivityLabel,
      isRequired: false,
      initialText: _flow.activityDescription,
    )..text.addListener(_remember);
  }

  void _remember() => _flow.activityDescription = _description.text.text;

  Future<void> _save() async => _flow.submitActivity(_description.value);

  @override
  void dispose() {
    _form.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final muted = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: context.tokens.colors.muted);
    return AppForm(
      controller: _form,
      onSave: _save,
      primaryLabel: l10n.onboardingNext,
      children: [
        StepHeader(
          flow: _flow,
          title: l10n.cobaltoActivityTitle,
          intro: l10n.cobaltoActivityIntro,
        ),
        AppTextField(
          field: _description,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          autofillHints: const [],
          maxLines: _descriptionLines,
          textCapitalization: TextCapitalization.sentences,
          helperText: l10n.cobaltoActivityHelp,
        ),
        CobaltoFormCard(
          key: const ValueKey('activity-matches'),
          title: l10n.cobaltoActivityMatchesTitle,
          children: [Text(l10n.cobaltoActivityMatchesPending, style: muted)],
        ),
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
