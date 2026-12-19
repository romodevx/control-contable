import 'dart:async';

import 'package:control_contable/api/generated/models/document_draft.dart';
import 'package:control_contable/api/generated/models/document_draft_direction.dart';
import 'package:control_contable/api/generated/models/field_error.dart' as api;
import 'package:control_contable/api/generated/models/income.dart';
import 'package:control_contable/api/generated/models/withholding_preview.dart';
import 'package:control_contable/core/fiscal/withholding_preview_loader.dart';
import 'package:control_contable/core/forms/app_form.dart';
import 'package:control_contable/core/forms/field_error.dart';
import 'package:control_contable/core/forms/flexible_date.dart';
import 'package:control_contable/core/forms/form_leave_guard.dart';
import 'package:control_contable/core/forms/form_notice.dart';
import 'package:control_contable/core/forms/money.dart';
import 'package:control_contable/core/forms/server_field_errors.dart';
import 'package:control_contable/core/records/record_save.dart';
import 'package:control_contable/core/widgets/cobalto/page_header.dart';
import 'package:control_contable/core/widgets/cobalto/redesign_switch.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_draft_review.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_scan_action.dart';
import 'package:control_contable/features/incomes/application/income_defaults_loader.dart';
import 'package:control_contable/features/incomes/application/income_form_model.dart';
import 'package:control_contable/features/incomes/application/income_form_request.dart';
import 'package:control_contable/features/incomes/application/income_records.dart';
import 'package:control_contable/features/incomes/application/income_save.dart';
import 'package:control_contable/features/incomes/data/incomes_repository.dart';
import 'package:control_contable/features/incomes/domain/income_preview_query.dart';
import 'package:control_contable/features/incomes/presentation/cobalto/income_form_cobalto.dart';
import 'package:control_contable/features/incomes/presentation/income_form_copy.dart';
import 'package:control_contable/features/incomes/presentation/income_form_fields.dart';
import 'package:control_contable/features/incomes/presentation/income_save_feedback.dart';
import 'package:control_contable/features/incomes/presentation/income_withholding_card.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The income form of one taxpayer, new or edit (the model says which):
/// defaults prefilled and refreshed as the context changes, *Guardar*
/// (back to the list) and, for a new income, *Guardar y crear otro* (stay,
/// keep the context); the withholdings derived live by the server from
/// the facts asked (read-only card, ADR-0008); idempotent retries (a
/// client id on create, a merge-patch of only the changed fields on edit),
/// server verdicts on their fields, non-blocking warnings, the paywall on
/// `402`.
class IncomeFormPage extends ConsumerStatefulWidget {
  /// The form for [taxpayerId] over the model [createModel] builds.
  const new({required this.taxpayerId, required this.createModel, super.key});

  /// Whose income.
  final String taxpayerId;

  /// Builds the form's model once.
  final IncomeFormModel Function() createModel;

  @override
  ConsumerState<IncomeFormPage> createState() => _IncomeFormPageState();
}

class _IncomeFormPageState extends ConsumerState<IncomeFormPage> {
  late final IncomeFormModel _model = widget.createModel();
  late final IncomeDefaultsLoader _defaults = IncomeDefaultsLoader(
    _model,
    (key) => ref
        .read(incomesRepositoryProvider)
        .defaults(
          taxpayerId: widget.taxpayerId,
          regime: key.regime,
          on: key.on,
          platformActivity: key.activity,
        ),
  );
  late final WithholdingPreviewLoader<IncomePreviewQuery> _preview =
      WithholdingPreviewLoader(
        source: _model,
        query: () => _model.previewQuery,
        initial: switch (_model.editing?.withholding) {
          final stored? => WithholdingPreview(
            withholding: stored,
            warnings: const [],
          ),
          null => null,
        },
        fetch: (query) => ref
            .read(incomesRepositoryProvider)
            .previewWithholdings(taxpayerId: widget.taxpayerId, query: query),
      );
  bool _moreOpen = false;
  String? _notice;
  bool _isLeaving = false;
  DocumentDraft? _aiDraft;

  void _applyAiDraft(DocumentDraft draft) {
    final fields = draft.fields;
    if (fields.issuedOn?.value case final day?) {
      final issuedOn = DateTime.tryParse(day);
      if (issuedOn != null) {
        _model.invoicedOn.text.text = formatDate(issuedOn);
        if (_model.isAccrual) {
          _model.bookingDate.text.text = formatDate(issuedOn);
        }
      }
    }
    if (fields.subtotalCents?.value case final cents?) {
      _model.amount.text.text = formatCentavos(cents);
    }
    if (fields.ivaCents?.value case final cents?) {
      _model.ivaAmount.text.text = formatCentavos(cents);
    }
    if (fields.cfdiUuid?.value case final uuid?) {
      _model.cfdiUuid.text.text = uuid;
    }
    setState(() => _aiDraft = draft);
  }

  @override
  void initState() {
    super.initState();
    // Starts the first defaults request.
    _defaults.failed.addListener(_refresh);
  }

  void _refresh() => setState(() {});

  AppLocalizations get _l10n => AppLocalizations.of(context);

  /// Sends the form; the stored income, or `null` when it was not saved
  /// (the page already says why). An edit that changed nothing sends
  /// nothing and answers the stored income.
  Future<Income?> _persist() async {
    final missing = _model.missingChoices;
    if (missing.isNotEmpty) {
      _model.form.showServerErrors(missing);
      return null;
    }
    final records = ref.read(incomeRecordsProvider);
    final IncomeSaveOutcome outcome;
    if (_model.editing case final stored?) {
      final patch = _model.toPatch(stored);
      if (patch.isEmpty) return stored;
      setState(() => _notice = null);
      outcome = await updateIncome(
        records,
        widget.taxpayerId,
        stored.id,
        patch,
      );
    } else {
      setState(() => _notice = null);
      outcome = await saveIncome(records, widget.taxpayerId, _model.toCreate());
    }
    if (!mounted) return null;
    switch (outcome) {
      case RecordSaved(record: final income):
        return income;
      case RecordNeedsPlan(:final isTrialCap):
        showIncomePaywall(context, isTrialCap: isTrialCap);
      case RecordRejected(:final details):
        _showVerdict(details);
      case RecordNotSaved(:final notice):
        setState(() => _notice = incomeSaveNoticeText(notice, _l10n));
    }
    return null;
  }

  void _showVerdict(List<api.FieldError> details) {
    final verdict = matchServerFieldErrors(
      details,
      fieldsByPath: _model.fieldsByPath,
      describe: (detail) => describeIncomeDetail(detail, _l10n),
    );
    _model.form.showServerErrors(verdict.matched);
    if (verdict.unmatched.isEmpty) return;
    setState(() {
      _notice = verdict.unmatched
          .map((d) => describeFieldError(describeIncomeDetail(d, _l10n), _l10n))
          .toSet()
          .join(' ');
    });
  }

  Future<void> _save() async {
    final income = await _persist();
    if (income == null || !mounted) return;
    if (!identical(income, _model.editing)) {
      showIncomeSavedToast(
        ScaffoldMessenger.of(context),
        _l10n,
        income.warnings,
        undo: ref.read(incomesUndoProvider),
        updated: _model.isEditing,
      );
    }
    _leave();
  }

  Future<bool> _saveForNext() async {
    final income = await _persist();
    if (income == null || !mounted) return false;
    _model.startNextSession();
    showIncomeSavedToast(
      ScaffoldMessenger.of(context),
      _l10n,
      income.warnings,
      undo: ref.read(incomesUndoProvider),
      overForm: true,
    );
    return true;
  }

  void _leave() {
    if (_isLeaving || !mounted) return;
    _isLeaving = true;
    Navigator.of(context).pop();
  }

  Future<void> _requestLeave() async {
    if (_model.form.isDirty &&
        !await confirmDiscardRecord(context, title: _l10n.incomeDiscardTitle)) {
      return;
    }
    _leave();
  }

  @override
  void dispose() {
    _preview.dispose();
    _defaults.dispose();
    _model.dispose();
    super.dispose();
  }

  /// What sits above the fields in both looks: the AI scan entry (only
  /// with `module_aiassist`), its draft, the page's notices.
  List<Widget> _leading() => [
    AiScanAction(
      taxpayerId: widget.taxpayerId,
      direction: DocumentDraftDirection.income,
      onDraft: _applyAiDraft,
    ),
    if (_aiDraft case final draft?) AiDraftReview(draft: draft),
    if (_notice case final notice?) FormNotice(message: notice),
    if (_defaults.failed.value)
      FormNotice(
        message: _l10n.incomeDefaultsFailed,
        tone: FormNoticeTone.info,
      ),
  ];

  Widget get _card => IncomeWithholdingCard(model: _model, loader: _preview);

  void _toggleMore() =>
      setState(() => _moreOpen = !incomeMoreOpen(_model, moreOpen: _moreOpen));

  @override
  Widget build(BuildContext context) => FormLeaveGuard(
    onLeave: _requestLeave,
    child: watchRedesign(ref) ? _cobalto(context) : _legacy(),
  );

  Widget _legacy() => Scaffold(
    appBar: AppBar(
      title: Text(
        _model.isEditing ? _l10n.incomeEditTitle : _l10n.incomeFormTitle,
      ),
    ),
    body: ListenableBuilder(
      listenable: _model,
      builder: (context, _) => AppForm(
        controller: _model.form,
        onSave: _save,
        onSaveForNext: _model.isEditing ? null : _saveForNext,
        allowCreateAnother: !_model.isEditing,
        onCancel: () => unawaited(_requestLeave()),
        children: [
          ..._leading(),
          ...incomeFormFields(
            context,
            model: _model,
            card: _card,
            moreOpen: _moreOpen,
            onToggleMore: _toggleMore,
          ),
        ],
      ),
    ),
  );

  /// AgregarIngreso (RD-5.1): the same form, its header with a close
  /// control (the guarded leave, in place of *Cancelar*) and its cards.
  Widget _cobalto(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          CobaltoPageHeader(
            title: _model.isEditing
                ? _l10n.incomeEditTitle
                : _l10n.cobaltoIncomeFormTitle,
            onAction: () => unawaited(_requestLeave()),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: _model,
              builder: (context, _) => AppForm(
                controller: _model.form,
                onSave: _save,
                onSaveForNext: _model.isEditing ? null : _saveForNext,
                allowCreateAnother: !_model.isEditing,
                primaryLabel: _model.isEditing ? null : _l10n.cobaltoIncomeSave,
                children: [
                  ..._leading(),
                  ...cobaltoIncomeFormSections(
                    context,
                    model: _model,
                    card: _card,
                    moreOpen: _moreOpen,
                    onToggleMore: _toggleMore,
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
