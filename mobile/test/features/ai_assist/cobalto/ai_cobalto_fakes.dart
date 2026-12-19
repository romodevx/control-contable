import 'dart:async';
import 'dart:io';

import 'package:control_contable/api/generated/models/access_level.dart';
import 'package:control_contable/api/generated/models/activity_link.dart';
import 'package:control_contable/api/generated/models/ai_consent_state.dart';
import 'package:control_contable/api/generated/models/ai_quota.dart';
import 'package:control_contable/api/generated/models/ai_quota_counter.dart';
import 'package:control_contable/api/generated/models/ai_quota_state.dart';
import 'package:control_contable/api/generated/models/deductibility_advice.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_request.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_source.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_verdict.dart';
import 'package:control_contable/api/generated/models/document_draft.dart';
import 'package:control_contable/api/generated/models/document_draft_direction.dart';
import 'package:control_contable/api/generated/models/document_draft_fields.dart';
import 'package:control_contable/api/generated/models/document_draft_source.dart';
import 'package:control_contable/api/generated/models/document_draft_warning.dart';
import 'package:control_contable/api/generated/models/draft_cents.dart';
import 'package:control_contable/api/generated/models/draft_date.dart';
import 'package:control_contable/api/generated/models/draft_string.dart';
import 'package:control_contable/api/generated/models/legal_citation.dart';
import 'package:control_contable/api/generated/models/legal_citation_origin.dart';
import 'package:control_contable/api/generated/models/legal_document_code.dart';
import 'package:control_contable/api/generated/models/payment_method.dart';
import 'package:control_contable/api/generated/models/warning_code.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/golden_harness.dart';

/// The AI quota the fake answers: 3 of 10 scans, [adviceUsed] advice used.
AiQuota aiQuota({
  int adviceUsed = 3,
  int adviceLimit = 10,
  bool upgradeRequired = false,
  bool accepted = false,
}) => AiQuota(
  scans: const AiQuotaCounter(used: 3, limit: 10),
  advice: AiQuotaCounter(used: adviceUsed, limit: adviceLimit),
  accessLevel: AccessLevel.trial,
  resetsAt: null,
  upgradeRequired: upgradeRequired,
  consent: AiConsentState(currentVersion: 'aviso-v3', accepted: accepted),
);

/// A configurable AI repository: queued advice answers (an advice or an
/// exception each), the recorded consent versions and advice requests.
class FakeAiRepository implements AiAssistRepository {
  /// Answers of [advise], in order; the last one repeats.
  final adviceAnswers = <Object>[aiAdvice];

  /// Every advice request.
  final adviceRequests = <DeductibilityAdviceRequest>[];

  /// Every consent version accepted.
  final consents = <String>[];

  /// Answer of [getQuota].
  AiQuota quota = aiQuota();

  /// When set, [advise] waits on it.
  Completer<DeductibilityAdvice>? pendingAdvice;

  @override
  Future<AiQuota> getQuota() async => quota;

  @override
  Future<void> acceptConsent(String version) async => consents.add(version);

  @override
  Future<DocumentDraft> upload({
    required File file,
    required String idempotencyKey,
    required String taxpayerId,
  }) async => aiDraft;

  @override
  Future<DeductibilityAdvice> advise({
    required String taxpayerId,
    required String idempotencyKey,
    required DeductibilityAdviceRequest request,
  }) async {
    adviceRequests.add(request);
    if (pendingAdvice case final pending?) return await pending.future;
    final next = adviceAnswers.length > 1
        ? adviceAnswers.removeAt(0)
        : adviceAnswers.first;
    if (next is Exception) throw next;
    return next as DeductibilityAdvice;
  }
}

/// An API error with [status] and the problem [code].
DioException aiError(int status, String code) => DioException(
  requestOptions: RequestOptions(),
  response: Response<Object?>(
    requestOptions: RequestOptions(),
    statusCode: status,
    data: {
      'error': {'code': code},
    },
  ),
);

/// A complete advice request.
const DeductibilityAdviceRequest aiAdviceRequest = DeductibilityAdviceRequest(
  regimeCode: '612',
  description: 'Papelería Lumen',
  amountCents: 145000,
  paymentMethod: PaymentMethod.cardCredit,
  hasCfdi: true,
  paidOn: '2026-12-09',
  categoryCode: 'papeleria',
);

/// The server legend, shown as sent.
const String aiLegend =
    'Esto es un aproximado. No todos los gastos aplican para tu giro '
    'comercial.';

/// A "parcial" answer with the AI, its legal basis and conditions.
const DeductibilityAdvice aiAdvice = DeductibilityAdvice(
  verdict: DeductibilityAdviceVerdict.parcial,
  reasons: ['Sólo una parte de este gasto es deducible o tiene topes.'],
  legalBasis: 'LISR 28',
  conditions: ['Conserva el CFDI y el comprobante de pago.'],
  legend: aiLegend,
  source: DeductibilityAdviceSource.rulesAi,
  suggestedCategoryCode: 'papeleria',
  quota: AiQuotaState(
    used: 3,
    limit: 10,
    resetsAt: null,
    upgradeRequired: false,
  ),
);

/// A rules-only answer without a legal basis.
const DeductibilityAdvice aiAdviceNoBasis = DeductibilityAdvice(
  verdict: DeductibilityAdviceVerdict.deducible,
  reasons: ['Es indispensable para tu actividad.'],
  legalBasis: '',
  conditions: [],
  legend: aiLegend,
  source: DeductibilityAdviceSource.rules,
  suggestedCategoryCode: 'papeleria',
  quota: AiQuotaState(
    used: 0,
    limit: 10,
    resetsAt: null,
    upgradeRequired: false,
  ),
);

/// A curated citation with synthetic text (never the law's own words).
const LegalCitation aiCitationRule = LegalCitation(
  id: 'LISR:27:I',
  document: LegalDocumentCode.lisr,
  reference: 'Artículo 27, fracción I',
  excerpt: 'Texto sintético de prueba sobre gastos de la actividad.',
  officialUrl: 'https://www.diputados.gob.mx/LeyesBiblio/pdf/LISR.pdf',
  publishedOn: '2026-11-13',
  origin: LegalCitationOrigin.rule,
);

/// A retrieved citation of an annex, with synthetic text.
const LegalCitation aiCitationAnnex = LegalCitation(
  id: 'RMF_ANEXO_7:2.1',
  document: LegalDocumentCode.rmfAnexo7,
  reference: 'Regla 2.1',
  excerpt: 'Otro texto sintético de prueba para un anexo.',
  officialUrl: 'https://www.sat.gob.mx/anexo-7',
  publishedOn: '2026-12-01',
  origin: LegalCitationOrigin.retrieved,
);

/// [aiAdvice] grounded: two citations, the corpus version and the
/// expense related to the activity.
final DeductibilityAdvice aiAdviceGrounded = aiAdvice.copyWith(
  citations: const [aiCitationRule, aiCitationAnnex],
  corpusVersion: '2027.0',
  activityLink: ActivityLink.related,
);

/// A read invoice: the issuer RFC below the review threshold.
const DocumentDraft aiDraft = DocumentDraft(
  source: DocumentDraftSource.ai,
  direction: DocumentDraftDirection.expense,
  fields: DocumentDraftFields(
    issuerName: DraftString(value: 'Papelería Lumen', confidence: .96),
    issuerRfc: DraftString(value: 'ABC010101AB1', confidence: .42),
    issuedOn: DraftDate(value: '2026-12-09', confidence: .93),
    subtotalCents: DraftCents(value: 125000, confidence: .95),
    ivaCents: DraftCents(value: 20000, confidence: .95),
    totalCents: DraftCents(value: 145000, confidence: .97),
  ),
  suggestedCategoryCode: null,
  warnings: [],
  quota: AiQuotaState(
    used: 4,
    limit: 10,
    resetsAt: null,
    upgradeRequired: false,
  ),
);

/// [aiDraft] with a server warning, read as an income.
final DocumentDraft aiDraftOtherForm = aiDraft.copyWith(
  direction: DocumentDraftDirection.income,
  warnings: const [
    DocumentDraftWarning(
      code: WarningCode.$unknown,
      message: 'El RFC receptor no coincide con el tuyo.',
    ),
  ],
);

/// One cell: [flags] on, the [brightness] and [textScale] given.
GoldenCase aiCase(
  String name, {
  Set<AppModule> flags = const {AppModule.aiAssist, AppModule.redesignCobalto},
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) {
  final scale = textScale.toString().replaceAll('.', '_');
  return (
    name: '$name, ${brightness.name}, text ×$textScale',
    fileName: '${name}_${brightness.name}_x$scale',
    brightness: brightness,
    textScale: textScale,
    enabled: flags,
  );
}

/// The whole page a golden captures.
const Key aiScreenKey = ValueKey('ai-screen');

/// Pumps [child] in a page of the app's theme under [golden]'s flags: a
/// [sheet] sits at the bottom on a sheet's surface, as a modal bottom sheet
/// draws it; anything else scrolls in the page. [animate] off mutes the
/// tickers, so a progress indicator lets the frame settle.
Future<void> pumpAi(
  WidgetTester tester,
  Widget child, {
  GoldenCase? golden,
  List<Override> overrides = const [],
  bool sheet = false,
  bool animate = true,
}) => pumpGolden(
  tester,
  child,
  golden ?? aiCase('test'),
  overrides: overrides,
  wrap: (screen) => RepaintBoundary(
    key: aiScreenKey,
    child: TickerMode(
      enabled: animate,
      child: Scaffold(
        body: sheet
            ? Align(alignment: Alignment.bottomCenter, child: _Sheet(screen))
            : SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: screen,
                ),
              ),
      ),
    ),
  ),
);

/// The surface and top corners of a modal bottom sheet.
class _Sheet extends StatelessWidget {
  const new(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final sheet = Theme.of(context).bottomSheetTheme;
    return Material(
      color: sheet.backgroundColor ?? Theme.of(context).colorScheme.surface,
      shape:
          sheet.shape ??
          const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
