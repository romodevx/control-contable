import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:control_contable/api/generated/models/access_level.dart';
import 'package:control_contable/api/generated/models/ai_consent_state.dart';
import 'package:control_contable/api/generated/models/ai_quota.dart';
import 'package:control_contable/api/generated/models/ai_quota_counter.dart';
import 'package:control_contable/api/generated/models/ai_quota_state.dart';
import 'package:control_contable/api/generated/models/deductibility_advice.dart';
import 'package:control_contable/api/generated/models/deductibility_advice_request.dart';
import 'package:control_contable/api/generated/models/document_draft.dart';
import 'package:control_contable/api/generated/models/document_draft_direction.dart';
import 'package:control_contable/api/generated/models/document_draft_fields.dart';
import 'package:control_contable/api/generated/models/document_draft_source.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/core/theme/app_theme.dart';
import 'package:control_contable/core/theme/design_direction.dart';
import 'package:control_contable/core/theme/directions/cobalto.dart'
    as cobalto_theme;
import 'package:control_contable/core/theme/directions/confianza_sobria.dart';
import 'package:control_contable/features/ai_assist/data/ai_assist_repository.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_scan_action.dart';
import 'package:control_contable/features/ai_assist/presentation/cobalto/ai_consent_cobalto.dart';
import 'package:control_contable/features/ai_assist/presentation/cobalto/ai_scan_sheet_cobalto.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages, reason: Fakes the image picker platform.
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

class _FakeRepository implements AiAssistRepository {
  final uploadCompleter = Completer<DocumentDraft>();
  int quotaCalls = 0;
  int uploadCalls = 0;
  int consentCalls = 0;
  final consentVersions = <String>[];
  bool delayUpload = false;

  @override
  Future<AiQuota> getQuota() async {
    quotaCalls++;
    return const AiQuota(
      scans: AiQuotaCounter(used: 0, limit: 10),
      advice: AiQuotaCounter(used: 0, limit: 10),
      accessLevel: AccessLevel.trial,
      resetsAt: null,
      upgradeRequired: false,
      consent: AiConsentState(currentVersion: 'v1', accepted: false),
    );
  }

  @override
  Future<void> acceptConsent(String version) async {
    consentCalls++;
    consentVersions.add(version);
  }

  @override
  Future<DocumentDraft> upload({
    required File file,
    required String idempotencyKey,
    required String taxpayerId,
  }) {
    uploadCalls++;
    return delayUpload ? uploadCompleter.future : Future.value(_draft);
  }

  @override
  Future<DeductibilityAdvice> advise({
    required String taxpayerId,
    required String idempotencyKey,
    required DeductibilityAdviceRequest request,
  }) => throw UnimplementedError();
}

class _FakeImagePicker extends ImagePickerPlatform {
  // ignore: unnecessary_type_name_in_constructor, reason: Platform interface fakes need concrete constructors.
  _FakeImagePicker(this.file);

  final XFile file;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => file;
}

class _FakeFilePicker extends FilePickerPlatform {
  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    void Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => _LocalPlatformFile('/tmp/invoice.xml');
}

base class _LocalPlatformFile extends PlatformFile {
  // ignore: unnecessary_type_name_in_constructor, reason: Platform file fakes need concrete constructors.
  _LocalPlatformFile(String path) : uri = Uri.file(path);

  @override
  final Uri uri;

  @override
  String get name => 'invoice.xml';

  @override
  XFile get xFile => XFile(uri.toFilePath());

  @override
  int lengthSync() => 0;

  @override
  Future<int?> length() async => 0;

  @override
  Future<Uint8List> readAsBytes() async => Uint8List(0);

  @override
  Stream<Uint8List> readAsByteStream() => const Stream.empty();
}

/// The Cobalto direction (RD-6).
const DesignDirection cobaltoDirection = cobalto_theme.cobalto;

const _draft = DocumentDraft(
  source: DocumentDraftSource.ai,
  direction: DocumentDraftDirection.expense,
  fields: DocumentDraftFields(),
  suggestedCategoryCode: null,
  warnings: [],
  quota: AiQuotaState(
    used: 1,
    limit: 10,
    resetsAt: null,
    upgradeRequired: false,
  ),
);

void main() {
  late _FakeRepository repository;
  late ImagePickerPlatform originalImagePicker;
  late FilePickerPlatform originalFilePicker;
  var appliedDrafts = 0;

  setUp(() {
    repository = _FakeRepository();
    appliedDrafts = 0;
    originalImagePicker = ImagePickerPlatform.instance;
    originalFilePicker = FilePickerPlatform.instance;
    ImagePickerPlatform.instance = _FakeImagePicker(XFile('/tmp/invoice.jpg'));
    FilePickerPlatform.instance = _FakeFilePicker();
  });

  tearDown(() {
    ImagePickerPlatform.instance = originalImagePicker;
    FilePickerPlatform.instance = originalFilePicker;
  });

  Future<void> pumpAction(WidgetTester tester, {bool cobalto = false}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          aiAssistRepositoryProvider.overrideWithValue(repository),
          moduleEnabledProvider(AppModule.aiAssist).overrideWith((ref) => true),
          moduleEnabledProvider(AppModule.redesignCobalto)
              .overrideWith((ref) => cobalto),
        ],
        child: MaterialApp(
          theme: buildAppTheme(
            (cobalto ? cobaltoDirection : confianzaSobria).light,
            Brightness.light,
          ),
          locale: const Locale('es', 'MX'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: AiScanAction(
              taxpayerId: 'taxpayer-1',
              direction: DocumentDraftDirection.expense,
              onDraft: (_) => appliedDrafts++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('photo asks for consent, then applies the draft without saving', (
    tester,
  ) async {
    await pumpAction(tester);
    await tester.tap(find.text('Escanear factura'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elegir foto'));
    await tester.pumpAndSettle();

    expect(find.text('Aviso de privacidad'), findsOneWidget);
    expect(repository.uploadCalls, 0);

    await tester.tap(find.text('Aceptar y continuar'));
    await tester.pumpAndSettle();
    expect(
      find.text('Factura leída. Revisa los datos antes de guardar.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Usar datos'));
    await tester.pumpAndSettle();

    expect(appliedDrafts, 1);
    expect(repository.consentCalls, 1);
    expect(repository.uploadCalls, 1);
  });

  testWidgets('XML skips consent and applies its parsed draft without saving', (
    tester,
  ) async {
    await pumpAction(tester);
    await tester.tap(find.text('Escanear factura'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elegir PDF o XML'));
    await tester.pumpAndSettle();

    expect(find.text('Aviso de privacidad'), findsNothing);
    expect(
      find.text('Factura leída. Revisa los datos antes de guardar.'),
      findsOneWidget,
    );
    expect(repository.consentCalls, 0);
    expect(repository.uploadCalls, 1);

    await tester.tap(find.text('Usar datos'));
    await tester.pumpAndSettle();
    expect(appliedDrafts, 1);
  });

  testWidgets('disposing the form during upload ignores its completion', (
    tester,
  ) async {
    repository.delayUpload = true;
    await pumpAction(tester);
    await tester.tap(find.text('Escanear factura'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elegir PDF o XML'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());

    repository.uploadCompleter.complete(_draft);
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('source-sheet rebuilds reuse one quota request', (tester) async {
    await pumpAction(tester);
    await tester.tap(find.text('Escanear factura'));
    await tester.pumpAndSettle();
    expect(repository.quotaCalls, 1);

    tester.binding.platformDispatcher.textScaleFactorTestValue = 1.1;
    await tester.pump();
    expect(repository.quotaCalls, 1);
    tester.binding.platformDispatcher.clearTextScaleFactorTestValue();
  });

  group('RD-6.2 redesign flag', () {
    testWidgets('ON: the Cobalto notice records the version, then the '
        'Cobalto review fills the form', (tester) async {
      await pumpAction(tester, cobalto: true);
      await tester.tap(find.text('Escanear factura'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Elegir foto'));
      await tester.pumpAndSettle();

      expect(find.byType(CobaltoAiConsent), findsOneWidget);
      expect(repository.uploadCalls, 0);

      await tester.tap(find.text('Aceptar y continuar'));
      await tester.pumpAndSettle();
      expect(find.byType(CobaltoScanSheet), findsOneWidget);
      expect(repository.consentVersions, ['v1']);

      await tester.ensureVisible(find.text('Usar datos'));
      await tester.tap(find.text('Usar datos'));
      await tester.pumpAndSettle();
      expect(appliedDrafts, 1);
      expect(repository.uploadCalls, 1);
    });

    testWidgets('ON: declining sends nothing', (tester) async {
      await pumpAction(tester, cobalto: true);
      await tester.tap(find.text('Escanear factura'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Elegir foto'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();

      expect(find.byType(CobaltoAiConsent), findsNothing);
      expect(repository.consentCalls, 0);
      expect(repository.uploadCalls, 0);
    });

    testWidgets('OFF: the sheets of the old look', (tester) async {
      await pumpAction(tester);
      await tester.tap(find.text('Escanear factura'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Elegir foto'));
      await tester.pumpAndSettle();

      expect(find.text('Aviso de privacidad'), findsOneWidget);
      expect(find.byType(CobaltoAiConsent), findsNothing);
      await tester.tap(find.text('Aceptar y continuar'));
      await tester.pumpAndSettle();
      expect(find.byType(CobaltoScanSheet), findsNothing);
      expect(repository.consentVersions, ['v1']);
    });
  });
}
