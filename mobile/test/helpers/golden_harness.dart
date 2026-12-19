import 'dart:io';

import 'package:control_contable/app/app.dart' show appLocale;
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_repository.dart';
import 'package:control_contable/core/theme/app_theme.dart';
import 'package:control_contable/core/theme/design_direction.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'fake_flags_repository.dart';
import 'flag_variants.dart';

/// Logical size of every golden (PLAN-redesign-cobalto §2): 390×844, drawn
/// at device pixel ratio 1 so a golden pixel is a logical pixel.
const Size goldenSize = Size(390, 844);

/// System text scales every golden runs at: default and the 200% maximum.
const List<double> goldenTextScales = [1, 2];

/// Text rasterization differs between hosts; the goldens are rendered and
/// compared on macOS, where they were generated. Elsewhere (the Linux CI)
/// the golden tests are skipped with this reason, `null` on macOS.
final String? goldenSkipReason = Platform.isMacOS
    ? null
    : 'goldens are rendered on macOS; text rasterization differs here';

/// One cell of the golden matrix: a flag state, a brightness and a text
/// scale. `enabled` is the flags answer it is drawn under.
typedef GoldenCase = ({
  String name,
  String fileName,
  Brightness brightness,
  double textScale,
  Set<AppModule> enabled,
});

/// Every golden cell for [module]: ON and OFF (on top of [base]) × light
/// and dark × [goldenTextScales].
List<GoldenCase> goldenMatrix(
  AppModule module, {
  Set<AppModule> base = const {},
}) => [
  for (final variant in flagVariants(module, base: base))
    for (final brightness in Brightness.values)
      for (final scale in goldenTextScales)
        (
          name: '${variant.name}, ${brightness.name}, text ×$scale',
          fileName:
              '${variant.isOn ? 'on' : 'off'}_${brightness.name}'
              '_x${scale.toStringAsFixed(0)}',
          brightness: brightness,
          textScale: scale,
          enabled: variant.enabled,
        ),
];

/// The faces in pubspec.yaml, by family. Widget tests draw text in the
/// Ahem test face unless the real faces are loaded, so a face missing here
/// would silently draw Ahem: golden_harness_test pins this map to pubspec.
const Map<String, List<String>> goldenFaces = {
  'Public Sans': [
    'assets/fonts/PublicSans-400.ttf',
    'assets/fonts/PublicSans-500.ttf',
    'assets/fonts/PublicSans-600.ttf',
    'assets/fonts/PublicSans-700.ttf',
  ],
  'Source Serif 4': [
    'assets/fonts/SourceSerif4-600.ttf',
    'assets/fonts/SourceSerif4-700.ttf',
  ],
  'BricolageGrotesque': ['assets/fonts/BricolageGrotesque.ttf'],
  'InstrumentSans': ['assets/fonts/InstrumentSans.ttf'],
};

/// The Material icon font Flutter bundles with `uses-material-design`:
/// without it every [Icon] draws as an Ahem box.
const String _materialIconsAsset = 'fonts/MaterialIcons-Regular.otf';

/// Loads every bundled face and the Material icons into the test engine;
/// call from `setUpAll`.
Future<void> loadGoldenFonts() async {
  final icons = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load(_materialIconsAsset));
  await icons.load();
  for (final MapEntry(key: family, value: assets) in goldenFaces.entries) {
    final loader = FontLoader(family);
    for (final asset in assets) {
      loader.addFont(rootBundle.load(asset));
    }
    await loader.load();
  }
}

/// Wraps a screen inside the themed app (a `Scaffold`, a parent the screen
/// expects): it still reads the golden's theme and text scale.
typedef GoldenWrap = Widget Function(Widget screen);

/// Pumps [screen] for [golden]: the real [designDirectionProvider] under
/// the golden's flags answer, the golden's brightness and text scale, at
/// [goldenSize]. [overrides] go on top of the flags answer (repositories,
/// notifiers a screen needs); [wrap], when given, encloses [screen].
Future<void> pumpGolden(
  WidgetTester tester,
  Widget screen,
  GoldenCase golden, {
  List<Override> overrides = const [],
  GoldenWrap? wrap,
}) async {
  tester.view
    ..physicalSize = goldenSize
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        flagsRepositoryProvider.overrideWithValue(
          FakeFlagsRepository(golden.enabled),
        ),
        ...overrides,
      ],
      child: _GoldenApp(golden: golden, screen: wrap?.call(screen) ?? screen),
    ),
  );
  await tester.pumpAndSettle();
}

class _GoldenApp extends ConsumerWidget {
  const new({required this.golden, required this.screen});

  final GoldenCase golden;
  final Widget screen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final direction = ref.watch(designDirectionProvider);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(direction.light, Brightness.light),
      darkTheme: buildAppTheme(direction.dark, Brightness.dark),
      themeMode: golden.brightness == Brightness.dark
          ? ThemeMode.dark
          : ThemeMode.light,
      locale: appLocale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(golden.textScale)),
        child: child ?? const SizedBox.shrink(),
      ),
      home: screen,
    );
  }
}
