import 'dart:async';

import 'package:control_contable/api/generated/models/document_draft.dart';
import 'package:control_contable/api/generated/models/document_draft_direction.dart';
import 'package:control_contable/api/generated/models/expense.dart';
import 'package:control_contable/api/generated/models/field_error.dart' as api;
import 'package:control_contable/api/generated/models/payment_method.dart';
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
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/widgets/cobalto/page_header.dart';
import 'package:control_contable/core/widgets/cobalto/redesign_switch.dart';
import 'package:control_contable/core/widgets/load_status.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_advice_action.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_draft_review.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_scan_action.dart';
import 'package:control_contable/features/expenses/application/expense_catalog_loader.dart';
import 'package:control_contable/features/expenses/application/expense_form_model.dart';
import 'package:control_contable/features/expenses/application/expense_form_request.dart';
import 'package:control_contable/features/expenses/application/expense_records.dart';
import 'package:control_contable/features/expenses/application/expense_save.dart';
import 'package:control_contable/features/expenses/data/expenses_repository.dart';
import 'package:control_contable/features/expenses/domain/expense_preview_query.dart';
import 'package:control_contable/features/expenses/presentation/cobalto/expense_form_cobalto.dart';
import 'package:control_contable/features/expenses/presentation/expense_copy.dart';
import 'package:control_contable/features/expenses/presentation/expense_form_fields.dart';
import 'package:control_contable/features/expenses/presentation/expense_save_feedback.dart';
import 'package:control_contable/features/expenses/presentation/expense_withholding_card.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The expense form of one taxpayer, new or edit (the model says which):
/// the category catalog loaded for the regime and date, *Guardar* (back
/// to the list) and, for a new expense, *Guardar y crear otro* (stay, keep
/// the context); for a persona moral, what to withhold from the supplier,
/// derived live by the server (read-only card, ADR-0008); idempotent
/// retries (a client id on create, a merge-patch
/// of only the changed fields on edit), server verdicts on their fields,
/// non-blocking warnings, the paywall on `402`.
class ExpenseFormPage extends ConsumerStatefulWidget {
  /// The form for [taxpayerId] over the model [createModel] builds.
  const new({required this.taxpayerId, required this.createModel, super.key});

  /// Whose expense.
  final String taxpayerId;

  /// Builds the form's model once.
  final ExpenseFormModel Function() createModel;

  @override
  ConsumerState<ExpenseFormPage> createState() => _ExpenseFormPageState();
}

class _ExpenseFormPageState extends ConsumerState<ExpenseFormPage> {
  late final ExpenseFormModel _model = widget.createModel();
  late final ExpenseCatalogLoader _catalog = ExpenseCatalogLoader(
    _model,
    (query) => ref
        .read(expensesRepositoryProvider)
        .categories(
          taxpayerId: widget.taxpayerId,
          regime: query.regime,
          on: query.on,
        ),
  );
  late final WithholdingPreviewLoader<ExpensePreviewQuery> _preview =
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
            .read(expensesRepositoryProvider)
            .previewWithholdings(taxpayerId: widget.taxpayerId, query: query),
      );
  bool _moreOpen = false;
  bool? _supplierOpen;
  String? _notice;
  bool _isLeaving = false;
  DocumentDraft? _aiDraft;

  void _applyAiDraft(DocumentDraft draft) {
    final fields = draft.fields;
    if (fields.issuedOn?.value case final day?) {
      final issuedOn = DateTime.tryParse(day);
      if (issuedOn != null) _model.paidOn.text.text = formatDate(issuedOn);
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
    final payment = fields.paymentMethod?.value;
    if (payment != null &&
        PaymentMethod.$valuesDefined.any((item) => item.json == payment)) {
      _model.paymentMethod.value = payment;
    }
    final category = draft.suggestedCategoryCode;
    if (category != null &&
        (_model.catalog?.items.any((item) => item.code == category) ?? false)) {
      _model.category.value = category;
    }
    setState(() => _aiDraft = draft);
  }

  @override
  void initState() {
    super.initState();
    // Starts the first catalog request.
    _catalog.failed.addListener(_refresh);
  }

  void _refresh() => setState(() {});

  AppLocalizations get _l10n => AppLocalizations.of(context);

  /// Sends the form; the stored expense, or `null` when it was not saved
  /// (the page already says why). An edit that changed nothing sends
  /// nothing and answers the stored expense.
  Future<Expense?> _persist() async {
    final records = ref.read(expenseRecordsProvider);
    final ExpenseSaveOutcome outcome;
    if (_model.editing case final stored?) {
      final patch = _model.toPatch(stored);
      if (patch.isEmpty) return stored;
      setState(() => _notice = null);
      outcome = await updateExpense(
        records,
        widget.taxpayerId,
        stored.id,
        patch,
      );
    } else {
      setState(() => _notice = null);
      outcome = await saveExpense(
        records,
        widget.taxpayerId,
        _model.toCreate(),
      );
    }
    if (!mounted) return null;
    switch (outcome) {
      case RecordSaved(record: final expense):
        return expense;
      case RecordNeedsPlan(:final isTrialCap):
        showExpensePaywall(context, isTrialCap: isTrialCap);
      case RecordRejected(:final details):
        _showVerdict(details);
      case RecordNotSaved(:final notice):
        setState(() => _notice = expenseSaveNoticeText(notice, _l10n));
    }
    return null;
  }

  void _showVerdict(List<api.FieldError> details) {
    final verdict = matchServerFieldErrors(
      details,
      fieldsByPath: _model.fieldsByPath,
      describe: (detail) => describeExpenseDetail(detail, _l10n),
    );
    _model.form.showServerErrors(verdict.matched);
    if (verdict.unmatched.isEmpty) return;
    setState(() {
      _notice = verdict.unmatched
          .map(
            (d) => describeFieldError(describeExpenseDetail(d, _l10n), _l10n),
          )
          .toSet()
          .join(' ');
    });
  }

  void _toast(Expense expense, {bool updated = false, bool overForm = false}) =>
      showExpenseSavedToast(
        ScaffoldMessenger.of(context),
        _l10n,
        expense.warnings,
        undo: ref.read(expensesUndoProvider),
        updated: updated,
        overForm: overForm,
      );

  Future<void> _save() async {
    final expense = await _persist();
    if (expense == null || !mounted) return;
    if (!identical(expense, _model.editing)) {
      _toast(expense, updated: _model.isEditing);
    }
    _leave();
  }

  Future<bool> _saveForNext() async {
    final expense = await _persist();
    if (expense == null || !mounted) return false;
    _model.startNextSession();
    setState(() => _supplierOpen = null);
    _toast(expense, overForm: true);
    return true;
  }

  void _leave() {
    if (_isLeaving || !mounted) return;
    _isLeaving = true;
    Navigator.of(context).pop();
  }

  Future<void> _requestLeave() async {
    if (_model.form.isDirty &&
        !await confirmDiscardRecord(
          context,
          title: _l10n.expenseDiscardTitle,
        )) {
      return;
    }
    _leave();
  }

  @override
  void dispose() {
    _preview.dispose();
    _catalog.dispose();
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormLeaveGuard(
    onLeave: _requestLeave,
    child: watchRedesign(ref) ? _cobalto() : _legacy(),
  );

  Widget _legacy() => Scaffold(
    appBar: AppBar(
      title: Text(
        _model.isEditing ? _l10n.expenseEditTitle : _l10n.expenseFormTitle,
      ),
    ),
    body: ListenableBuilder(listenable: _model, builder: _body),
  );

  /// Capturar (RD-5.2): the same form, its header with a close control
  /// (the guarded leave, in place of *Cancelar*) and its cards.
  Widget _cobalto() => Scaffold(
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          CobaltoPageHeader(
            title: _model.isEditing
                ? _l10n.expenseEditTitle
                : _l10n.cobaltoExpenseFormTitle,
            onAction: () => unawaited(_requestLeave()),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: _model,
              builder: (context, _) => _body(context, null, cobalto: true),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _body(BuildContext context, Widget? _, {bool cobalto = false}) {
    final catalog = _model.catalog;
    if (catalog == null) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.gutter),
        child: _catalog.failed.value
            ? LoadFailed(
                message: _l10n.expenseCategoriesLoadFailed,
                onRetry: _catalog.retry,
              )
            : LoadStatus(message: _l10n.expenseCategoriesLoading, busy: true),
      );
    }
    final open = expenseSections(
      _model,
      moreOpen: _moreOpen,
      supplierOpen: _supplierOpen,
    );
    final parts = expenseFormParts(
      context,
      model: _model,
      legend: catalog.legend,
      categoryUsage: ref.watch(categoryUsageProvider),
      open: open,
      onToggleMore: () => setState(() => _moreOpen = !open.more),
      onToggleSupplier: () => setState(() => _supplierOpen = !open.supplier),
      card: _model.isMoral
          ? ExpenseWithholdingCard(model: _model, loader: _preview)
          : null,
      advice: AiAdviceAction(
        taxpayerId: widget.taxpayerId,
        request: () => _model.adviceRequest,
      ),
    );
    return AppForm(
      controller: _model.form,
      onSave: _save,
      onSaveForNext: _model.isEditing ? null : _saveForNext,
      allowCreateAnother: !_model.isEditing,
      onCancel: cobalto ? null : () => unawaited(_requestLeave()),
      primaryLabel: cobalto && !_model.isEditing
          ? _l10n.cobaltoExpenseSave
          : null,
      children: [
        AiScanAction(
          taxpayerId: widget.taxpayerId,
          direction: DocumentDraftDirection.expense,
          onDraft: _applyAiDraft,
        ),
        if (_aiDraft case final draft?) AiDraftReview(draft: draft),
        if (_notice case final notice?) FormNotice(message: notice),
        if (_catalog.failed.value)
          FormNotice(
            message: _l10n.expenseCategoriesLoadFailed,
            tone: FormNoticeTone.info,
          ),
        if (cobalto)
          ...cobaltoExpenseFormSections(context, parts)
        else
          ...expenseFormFieldsOf(parts),
      ],
    );
  }
}
