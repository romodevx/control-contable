import 'dart:async';
import 'dart:io';

import 'package:control_contable/api/generated/models/access_level.dart';
import 'package:control_contable/api/generated/models/ai_consent_state.dart';
import 'package:control_contable/api/generated/models/ai_quota.dart';
import 'package:control_contable/api/generated/models/ai_quota_counter.dart';
import 'package:control_contable/api/generated/models/ai_quota_state.dart';
import 'package:control_contable/api/generated/models/deductibility_advice.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_request.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_source.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_verdict.dart';
import 'package:control_contable/api/generated/models/document_draft.dart';
import 'package:control_contable/api/generated/models/payment_method.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_advice_action.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repository implements AiAssistRepository {
  final results = <Object>[];
  DateTime? resetsAt;
  Completer<DeductibilityAdvice>? pending;
  final consents = <String>[];
  int adviseCalls = 0;

  @override
  Future<AiQuota> getQuota() async => AiQuota(
    scans: const AiQuotaCounter(used: 0, limit: 10),
    advice: const AiQuotaCounter(used: 300, limit: 300),
    accessLevel: AccessLevel.pro,
    resetsAt: resetsAt,
    upgradeRequired: false,
    consent: const AiConsentState(currentVersion: 'v2', accepted: false),
  );

  @override
  Future<void> acceptConsent(String version) async => consents.add(version);

  @override
  Future<DocumentDraft> upload({
    required File file,
    required String idempotencyKey,
    required String taxpayerId,
  }) => throw UnimplementedError();

  @override
  Future<DeductibilityAdvice> advise({
    required String taxpayerId,
    required String idempotencyKey,
    required DeductibilityAdviceRequest request,
  }) async {
    adviseCalls++;
    if (pending case final completer?) return await completer.future;
    final next = results.removeAt(0);
    if (next is Exception) throw next;
    return next as DeductibilityAdvice;
  }
}

const _request = DeductibilityAdviceRequest(
  regimeCode: '612',
  description: 'Gasolina',
  amountCents: 50000,
  paymentMethod: PaymentMethod.cardDebit,
  hasCfdi: true,
  paidOn: '2026-12-01',
);

const _advice = DeductibilityAdvice(
  verdict: DeductibilityAdviceVerdict.parcial,
  reasons: ['Sólo una parte de este gasto es deducible o tiene topes.'],
  legalBasis: 'LISR 28',
  conditions: ['Conserva el CFDI y el comprobante de pago.'],
  legend:
      'Esto es un aproximado. No todos los gastos aplican para tu giro '
      'comercial.',
  source: DeductibilityAdviceSource.rulesAi,
  suggestedCategoryCode: 'restaurantes',
  quota: AiQuotaState(
    used: 3,
    limit: 10,
    resetsAt: null,
    upgradeRequired: false,
  ),
);

DioException _error(int status, String code) => DioException(
  requestOptions: RequestOptions(),
  response: Response<Object?>(
    requestOptions: RequestOptions(),
    statusCode: status,
    data: {
      'error': {'code': code},
    },
  ),
);

void main() {
  late _Repository repository;

  setUp(() => repository = _Repository());

  Future<void> pump(
    WidgetTester tester, {
    bool enabled = true,
    DeductibilityAdviceRequest? request = _request,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          aiAssistRepositoryProvider.overrideWithValue(repository),
          moduleEnabledProvider(AppModule.aiAssist)
              .overrideWith((ref) => enabled),
        ],
        child: MaterialApp(
          locale: const Locale('es', 'MX'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: AiAdviceAction(taxpayerId: 't1', request: () => request),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('is hidden with the flag OFF', (tester) async {
    await pump(tester, enabled: false);

    expect(find.text('¿Es deducible?'), findsNothing);
  });

  testWidgets('shows verdict, reasons, conditions, basis, legend and quota', (
    tester,
  ) async {
    repository.results.add(_advice);
    await pump(tester);

    await tester.tap(find.text('¿Es deducible?'));
    await tester.pumpAndSettle();

    expect(find.text('Parcialmente deducible'), findsOneWidget);
    expect(find.text(_advice.reasons.single), findsOneWidget);
    expect(find.text(_advice.conditions.single), findsOneWidget);
    expect(find.text('Fundamento: LISR 28'), findsOneWidget);
    expect(find.text(_advice.legend), findsOneWidget);
    expect(find.text('Consultas con IA: 3/10'), findsOneWidget);
  });

  testWidgets('asks consent before sending a description to the AI', (
    tester,
  ) async {
    repository.results
      ..add(_error(403, 'consent_required'))
      ..add(_advice);
    await pump(tester);

    await tester.tap(find.text('¿Es deducible?'));
    await tester.pumpAndSettle();
    expect(find.text('Aviso de privacidad'), findsOneWidget);

    await tester.tap(find.text('Aceptar y continuar'));
    await tester.pumpAndSettle();

    expect(repository.consents, ['v2']);
    expect(find.text('Parcialmente deducible'), findsOneWidget);
  });

  testWidgets('a retryable failure offers a retry that succeeds', (
    tester,
  ) async {
    repository.results
      ..add(_error(503, 'upstream_unavailable'))
      ..add(_advice);
    await pump(tester);

    await tester.tap(find.text('¿Es deducible?'));
    await tester.pumpAndSettle();
    expect(
      find.text('El servicio no está disponible. Intenta más tarde.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();

    expect(repository.adviseCalls, 2);
    expect(find.text('Parcialmente deducible'), findsOneWidget);
  });

  testWidgets('incomplete form facts explain what is missing, no request', (
    tester,
  ) async {
    await pump(tester, request: null);

    await tester.tap(find.text('¿Es deducible?'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Captura el monto y la fecha, y elige una categoría o escribe '
        'una descripción.',
      ),
      findsOneWidget,
    );
    expect(repository.adviseCalls, 0);
  });

  testWidgets('quota exhausted shows the used quota and the reset day', (
    tester,
  ) async {
    // 2027-01-01 00:00 in Mexico City.
    repository
      ..resetsAt = DateTime.utc(2027, 1, 1, 6)
      ..results.add(_error(429, 'quota_exhausted'));
    await pump(tester);

    await tester.tap(find.text('¿Es deducible?'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Usaste 300 de 300 consultas con IA'),
      findsOneWidget,
    );
    expect(find.textContaining('1 de enero de 2027'), findsOneWidget);
  });

  testWidgets('the entry is disabled while a question is in flight', (
    tester,
  ) async {
    final slow = Completer<DeductibilityAdvice>();
    repository.pending = slow;
    await pump(tester);

    await tester.tap(find.text('¿Es deducible?'));
    await tester.pump();
    Navigator.of(tester.element(find.text('Revisando tu gasto…'))).pop();
    await tester.pumpAndSettle();

    final button = tester.widget<TextButton>(
      find.ancestor(
        of: find.text('¿Es deducible?'),
        matching: find.byWidgetPredicate((w) => w is TextButton),
      ),
    );
    expect(button.onPressed, isNull);
    slow.complete(_advice);
    await tester.pumpAndSettle();
  });
}
