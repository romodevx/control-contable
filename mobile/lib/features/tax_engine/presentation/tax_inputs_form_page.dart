import 'dart:async';

import 'package:control_contable/api/generated/models/tax_inputs.dart';
import 'package:control_contable/core/access/read_only_access.dart';
import 'package:control_contable/core/fiscal/tax_data_revision.dart';
import 'package:control_contable/core/forms/app_form.dart';
import 'package:control_contable/core/forms/form_leave_guard.dart';
import 'package:control_contable/core/forms/form_notice.dart';
import 'package:control_contable/core/time/clock.dart';
import 'package:control_contable/core/widgets/cobalto/form_card.dart';
import 'package:control_contable/core/widgets/cobalto/page_header.dart';
import 'package:control_contable/core/widgets/cobalto/redesign_switch.dart';
import 'package:control_contable/features/tax_engine/application/tax_inputs.dart';
import 'package:control_contable/features/tax_engine/application/tax_inputs_form_model.dart';
import 'package:control_contable/features/tax_engine/data/tax_engine_repository.dart';
import 'package:control_contable/features/tax_engine/presentation/monthly_payments_section.dart';
import 'package:control_contable/features/tax_engine/presentation/tax_input_fields.dart';
import 'package:control_contable/features/tax_engine/presentation/tax_inputs_feedback.dart';
import 'package:control_contable/features/tax_engine/presentation/tax_inputs_header.dart';
import 'package:control_contable/features/taxpayers/domain/periods.dart';
import 'package:control_contable/features/taxpayers/presentation/option_fields.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where the field opened at lands in the viewport (0 top, 1 bottom): high,
/// clear of the keyboard and the sticky footer.
const double _focusAlignment = 0.2;

/// The tax-inputs form of one regime and fiscal year (M5-27), a page of its
/// own (more than six fields for 612 and 601). Opens at the input the
/// estimate found missing; saves every value at once (PUT, idempotent),
/// then goes back to a refreshed estimate. A read-only account sees its
/// values; saving shows the paywall and keeps what was typed.
///
/// With `module_redesign_cobalto` on it is Cobalto DatosDelMes
/// (PLAN-redesign-cobalto RD-7.2): the same model, saving and states
/// under a Cobalto header (its back control is the guarded leave) with
/// the fields on one card. The flag is read here so both looks share one
/// state.
class TaxInputsFormPage extends ConsumerStatefulWidget {
  /// The form for [query] over the stored [inputs], opened at [focusKey].
  const new({
    required this.query,
    required this.inputs,
    this.focusKey,
    super.key,
  });

  /// Whose inputs: taxpayer, regime and fiscal year.
  final TaxInputsQuery query;

  /// What the server holds.
  final TaxInputs inputs;

  /// The input to open the form at (the estimate's first missing key).
  final String? focusKey;

  @override
  ConsumerState<TaxInputsFormPage> createState() => _TaxInputsFormPageState();
}

class _TaxInputsFormPageState extends ConsumerState<TaxInputsFormPage> {
  late final TaxInputsFormModel _model;
  bool _isModelReady = false;
  int? _openGroup;
  String? _notice;
  bool _isLeaving = false;

  AppLocalizations get _l10n => AppLocalizations.of(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isModelReady) return;
    _isModelReady = true;
    final year = widget.inputs.fiscalYear;
    _model = TaxInputsFormModel(
      widget.inputs,
      current: currentPeriod(ref.read(clockProvider)()),
      monthLabel: (month) =>
          _l10n.taxInputsMonthLabel(monthName(context, year, month)),
      checkRate: (value) => checkRate(value, _l10n, min: rateMin, max: rateMax),
    );
    _openGroup = _model.groupOf(_model.focusTarget(widget.focusKey)) ?? 0;
    WidgetsBinding.instance.addPostFrameCallback((_) => _focusTarget());
  }

  void _focusTarget() {
    final focus = _model.focusTarget(widget.focusKey)?.focusNode;
    if (!mounted || focus == null) return;
    focus.requestFocus();
    if (focus.context case final target?) {
      Scrollable.ensureVisible(target, alignment: _focusAlignment);
    }
  }

  Future<void> _save() async {
    final plan = _model.toUpdate();
    setState(() => _notice = null);
    final outcome = await saveTaxInputs(
      ref.read(taxEngineRepositoryProvider),
      widget.query,
      plan.values,
    );
    if (!mounted) return;
    switch (outcome) {
      case TaxInputsSaved():
        _afterSave();
      case TaxInputsNeedPlan():
        ref.read(readOnlyAccessProvider.notifier).markReadOnly();
        showTaxInputsPaywall(context);
      case TaxInputsRejected():
        _showVerdict(outcome, plan);
      case TaxInputsNotSaved(:final notice):
        setState(() => _notice = taxInputsNoticeText(notice, _l10n));
    }
  }

  void _showVerdict(TaxInputsRejected rejection, TaxInputsUpdatePlan plan) {
    final verdict = _model.showVerdict(
      rejection.details,
      plan,
      describe: (detail) => describeTaxInputDetail(detail, _l10n),
    );
    setState(() {
      _openGroup = verdict.group ?? _openGroup;
      if (verdict.hasUnmatched) _notice = _l10n.taxInputsSaveFailed;
    });
  }

  /// Every figure derived from the inputs (the estimates and breakdowns on
  /// the stack, History, Home) reads again; then back to where the form
  /// was opened from.
  void _afterSave() {
    ref.read(taxDataRevisionProvider.notifier).bump();
    showTaxInputsSavedToast(context);
    _leave();
  }

  void _leave() {
    if (_isLeaving || !mounted) return;
    _isLeaving = true;
    leaveTaxInputs(context);
  }

  Future<void> _requestLeave() async {
    if (_model.form.isDirty && !await confirmDiscardTaxInputs(context)) return;
    _leave();
  }

  void _toggleGroup(int group) =>
      setState(() => _openGroup = _openGroup == group ? null : group);

  @override
  void dispose() {
    _model.dispose();
    super.dispose();
  }

  /// The fields, in the order of the definitions.
  List<Widget> _fields() => [
    for (final entry in _model.entries)
      ?taxInputField(
        context,
        entry,
        query: widget.query,
        openGroup: _openGroup,
        onToggleGroup: _toggleGroup,
      ),
  ];

  @override
  Widget build(BuildContext context) => FormLeaveGuard(
    onLeave: _requestLeave,
    child: watchRedesign(ref) ? _cobalto(context) : _legacy(),
  );

  Widget _legacy() => Scaffold(
    appBar: AppBar(title: Text(_l10n.taxInputsTitle)),
    body: ListenableBuilder(
      listenable: _model.form,
      builder: (context, _) => AppForm(
        controller: _model.form,
        onSave: _save,
        onCancel: () => unawaited(_requestLeave()),
        children: [
          TaxInputsHeader(inputs: widget.inputs),
          if (_notice case final notice?) FormNotice(message: notice),
          ..._fields(),
        ],
      ),
    ),
  );

  /// DatosDelMes: the regime and year in the header, why the data
  /// matters, then the fields on one card over "Guardar y recalcular".
  Widget _cobalto(BuildContext context) {
    final inputs = widget.inputs;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            CobaltoPageHeader(
              title: _l10n.cobaltoTaxInputsTitle,
              subtitle: _l10n.taxInputsSubtitle(
                inputs.regimeCode,
                '${inputs.fiscalYear}',
              ),
              action: CobaltoHeaderAction.back,
              onAction: () => unawaited(_requestLeave()),
            ),
            Expanded(
              child: ListenableBuilder(
                listenable: _model.form,
                builder: (context, _) => AppForm(
                  controller: _model.form,
                  onSave: _save,
                  primaryLabel: _l10n.cobaltoTaxInputsSave,
                  children: [
                    Text(_l10n.taxInputsIntro, style: text.bodyMedium),
                    if (_notice case final notice?) FormNotice(message: notice),
                    CobaltoFormCard(
                      title: _l10n.cobaltoTaxInputsCard,
                      children: _fields(),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
