import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kontla/core/flags/app_module.dart';
import 'package:kontla/core/router/boot_splash_screen.dart';
import 'package:kontla/core/theme/app_colors.dart';
import 'package:kontla/core/theme/app_tokens.dart';
import 'package:kontla/core/theme/design_direction.dart';
import 'package:kontla/core/theme/directions/cobalto.dart';
import 'package:kontla/core/theme/directions/confianza_sobria.dart';
import 'package:kontla/features/home/presentation/home_screen.dart';

import '../../helpers/color_distance.dart';
import '../../helpers/fake_flags_repository.dart';
import '../../helpers/flag_variants.dart';
import '../../helpers/pump_app.dart';

/// WCAG 2.x contrast ratio, the method DIRECTIONS.md uses.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

const _textMin = 4.5;
const _nonTextMin = 3.0;

void _expectContrast(Map<String, (Color, Color)> pairs, double minimum) {
  for (final MapEntry(key: name, value: (fg, bg)) in pairs.entries) {
    expect(_contrast(fg, bg), greaterThanOrEqualTo(minimum), reason: name);
  }
}

ThemeData _themeOfHome(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(HomeScreen)));

/// Every text pair of a Cobalto palette: AA needs 4.5:1.
Map<String, (Color, Color)> _cobaltoTextPairs(AppColors c) => {
  'text/bg': (c.text, c.bg),
  'text/surface': (c.text, c.surface),
  'muted/bg': (c.muted, c.bg),
  'muted/surface': (c.muted, c.surface),
  'primary/bg': (c.primary, c.bg),
  'primary/surface': (c.primary, c.surface),
  'onPrimary/primary': (c.onPrimary, c.primary),
  'onPrimary/accent': (c.onPrimary, c.accent),
  'accent/bg': (c.accent, c.bg),
  'accent/surface': (c.accent, c.surface),
  'income/bg': (c.income, c.bg),
  'income/surface': (c.income, c.surface),
  'expense/bg': (c.expense, c.bg),
  'expense/surface': (c.expense, c.surface),
  'heroText/heroBg': (c.heroText, c.heroBg),
  'heroMuted/heroBg': (c.heroMuted, c.heroBg),
  'favor/bg': (c.favor, c.bg),
  'favor/surface': (c.favor, c.surface),
  'legendText/legendBg': (c.legendText, c.legendBg),
  // Muted is never meant for the legend, but a caption may land on the
  // tint: the pair is locked so it can.
  'muted/legendBg': (c.muted, c.legendBg),
  'error/bg': (c.error, c.bg),
  'error/surface': (c.error, c.surface),
  'onError(surface)/error': (c.surface, c.error),
};

/// Every non-text pair of a Cobalto palette (marks, outlines): 3:1. The
/// Capturar ring is decorative (the cobalt button it frames is the
/// control), so it is not a pair.
Map<String, (Color, Color)> _cobaltoNonTextPairs(AppColors c) => {
  'iva/surface': (c.iva, c.surface),
  'isr/surface': (c.isr, c.surface),
  'withholdings/surface': (c.withholdings, c.surface),
  'income/surface': (c.income, c.surface),
  'expense/surface': (c.expense, c.surface),
  'outline/surface': (c.outline, c.surface),
  'outline/bg': (c.outline, c.bg),
};

void main() {
  group('direction A · Confianza sobria resolves through the theme', () {
    testWidgets('light', (tester) async {
      await pumpKontlaApp(tester);
      final theme = _themeOfHome(tester);
      final tokens = theme.extension<AppTokens>()!;

      expect(tokens.colors.primary, const Color(0xFF1D4E89));
      expect(tokens.colors.bg, const Color(0xFFF5F7FA));
      expect(theme.brightness, Brightness.light);
      expect(theme.colorScheme.primary, tokens.colors.primary);
      expect(theme.colorScheme.surface, tokens.colors.surface);
      expect(theme.colorScheme.outline, tokens.colors.outline);
      expect(theme.scaffoldBackgroundColor, tokens.colors.bg);
      expect(tokens.typography.displayFamily, 'Source Serif 4');
      expect(tokens.typography.bodyFamily, 'Public Sans');
    });

    testWidgets('dark', (tester) async {
      await pumpKontlaApp(tester, brightness: Brightness.dark);
      final theme = _themeOfHome(tester);
      final tokens = theme.extension<AppTokens>()!;

      expect(tokens.colors.primary, const Color(0xFF8DB8EC));
      expect(tokens.colors.bg, const Color(0xFF0B1420));
      expect(theme.brightness, Brightness.dark);
      expect(theme.colorScheme.primary, tokens.colors.primary);
      expect(theme.colorScheme.onPrimary, tokens.colors.onPrimary);
    });

    testWidgets('widgets read tokens through context.tokens', (tester) async {
      await pumpKontlaApp(tester, brightness: Brightness.dark);
      final context = tester.element(find.byType(HomeScreen));

      expect(context.tokens, same(Theme.of(context).extension<AppTokens>()));
    });
  });

  testWidgets('swapping the direction re-themes without touching widgets', (
    tester,
  ) async {
    final swapped = DesignDirection(
      name: 'test',
      light: confianzaSobria.light.copyWith(
        colors: confianzaSobria.light.colors.copyWith(
          primary: const Color(0xFFA13F1C),
        ),
      ),
      dark: confianzaSobria.dark,
    );

    await pumpKontlaApp(
      tester,
      overrides: [designDirectionProvider.overrideWithValue(swapped)],
    );

    expect(_themeOfHome(tester).colorScheme.primary, const Color(0xFFA13F1C));
  });

  group('every documented contrast pair passes AA', () {
    final modes = {
      'light': confianzaSobria.light.colors,
      'dark': confianzaSobria.dark.colors,
    };
    for (final MapEntry(key: mode, value: c) in modes.entries) {
      test(mode, () {
        final textPairs = {
          'text/bg': (c.text, c.bg),
          'text/surface': (c.text, c.surface),
          'muted/surface': (c.muted, c.surface),
          'onPrimary/primary': (c.onPrimary, c.primary),
          'heroText/heroBg': (c.heroText, c.heroBg),
          'heroMuted/heroBg': (c.heroMuted, c.heroBg),
          'favor/surface': (c.favor, c.surface),
          'legendText/legendBg': (c.legendText, c.legendBg),
          'error/surface': (c.error, c.surface),
        };
        final nonTextPairs = {
          'iva/surface': (c.iva, c.surface),
          'isr/surface': (c.isr, c.surface),
          'withholdings/surface': (c.withholdings, c.surface),
          'income/surface': (c.income, c.surface),
          'expense/surface': (c.expense, c.surface),
          'outline/surface': (c.outline, c.surface),
        };
        _expectContrast(textPairs, _textMin);
        _expectContrast(nonTextPairs, _nonTextMin);
      });
    }
  });

  group('the redesign flag picks the direction', () {
    testWidgetsFlagOnOff('light', AppModule.redesignCobalto, (
      tester,
      variant,
    ) async {
      await pumpKontlaApp(tester, enabledModules: variant.enabled);
      final want = variant.isOn ? cobalto : confianzaSobria;

      expect(_themeOfHome(tester).extension<AppTokens>(), same(want.light));
    });

    testWidgetsFlagOnOff('dark', AppModule.redesignCobalto, (
      tester,
      variant,
    ) async {
      await pumpKontlaApp(
        tester,
        brightness: Brightness.dark,
        enabledModules: variant.enabled,
      );
      final theme = _themeOfHome(tester);
      final want = variant.isOn ? cobalto : confianzaSobria;

      expect(theme.extension<AppTokens>(), same(want.dark));
      expect(theme.brightness, Brightness.dark);
    });

    testWidgets('Cobalto maps onto Material like any direction', (
      tester,
    ) async {
      await pumpKontlaApp(tester, enabledModules: {AppModule.redesignCobalto});
      final theme = _themeOfHome(tester);
      final c = cobalto.light.colors;

      expect(theme.colorScheme.primary, c.primary);
      expect(theme.scaffoldBackgroundColor, c.bg);
      expect(theme.textTheme.displayLarge?.fontFamily, 'BricolageGrotesque');
      expect(theme.textTheme.bodyMedium?.fontFamily, 'InstrumentSans');
    });

    testWidgets('the theme waits for the flags: no screen is ever drawn in '
        'the old direction before the new one', (tester) async {
      final answer = Completer<Set<AppModule>>();
      await pumpKontlaApp(
        tester,
        flagsRepository: _CompleterFlagsRepository(answer),
        settle: false,
      );

      expect(find.byType(BootSplashScreen), findsOneWidget);
      expect(find.byType(HomeScreen), findsNothing);

      answer.complete({AppModule.redesignCobalto});
      await tester.pumpAndSettle();

      expect(_themeOfHome(tester).extension<AppTokens>(), same(cobalto.light));
    });

    testWidgets('pending flags keep the default direction (fail-closed)', (
      tester,
    ) async {
      await pumpKontlaApp(
        tester,
        flagsRepository: FakeFlagsRepository.never(),
        settle: false,
      );
      final splash = tester.element(find.byType(BootSplashScreen));

      expect(splash.tokens, same(confianzaSobria.light));
    });
  });

  group('every Cobalto contrast pair passes AA', () {
    final modes = {'light': cobalto.light.colors, 'dark': cobalto.dark.colors};
    for (final MapEntry(key: mode, value: c) in modes.entries) {
      test(mode, () {
        _expectContrast(_cobaltoTextPairs(c), _textMin);
        _expectContrast(_cobaltoNonTextPairs(c), _nonTextMin);
      });
    }
  });

  group('heroTint is the hero text at 12 % in every direction', () {
    final palettes = {
      'cobalto light': cobalto.light.colors,
      'cobalto dark': cobalto.dark.colors,
      'confianza sobria light': confianzaSobria.light.colors,
      'confianza sobria dark': confianzaSobria.dark.colors,
    };
    for (final MapEntry(key: name, value: c) in palettes.entries) {
      test(name, () {
        expect(c.heroTint, c.heroText.withValues(alpha: 0.12));
      });
    }
  });

  // Kontla brand identity & design system v1.0 (docs/design/BRAND.md §05,
  // §06, §16). Values the spec pins exactly; dark chart tones it leaves open.
  test('Cobalto light keeps the brand system values', () {
    final c = cobalto.light.colors;

    expect(c.bg, const Color(0xFFF3F5FB));
    expect(c.surface, const Color(0xFFFFFFFF));
    expect(c.text, const Color(0xFF0F1A3D));
    expect(c.muted, const Color(0xFF495878));
    expect(c.outline, const Color(0xFF7986A4));
    expect(c.border, const Color(0xFFDFE5F1));
    expect(c.primary, const Color(0xFF2340C8));
    expect(c.onPrimary, const Color(0xFFFFFFFF));
    expect(c.heroBg, const Color(0xFF14267F));
    expect(c.legendBg, const Color(0xFFEEF2FF));
    expect(c.legendText, const Color(0xFF14267F));
    expect(c.error, const Color(0xFFB42338));
    expect(c.income, const Color(0xFF087354));
    expect(c.favor, const Color(0xFF087354));
    expect(c.iva, const Color(0xFF2340C8));
    expect(c.withholdings, const Color(0xFF895000));
    expect(c.captureRing, const Color(0xFFEF482A));
    expect(c.heroMuted, const Color(0xFFC4D0FF));
    // Documented deviations from §16 (see cobalto.dart).
    expect(c.isr, const Color(0xFF9B3A9F));
    expect(c.expense, const Color(0xFFB83A1F));
  });

  test('Cobalto dark keeps the brand system values', () {
    final c = cobalto.dark.colors;

    expect(c.bg, const Color(0xFF0B1230));
    expect(c.surface, const Color(0xFF151F43));
    expect(c.text, const Color(0xFFF3F5FB));
    expect(c.muted, const Color(0xFFB9C6E6));
    expect(c.outline, const Color(0xFF7184AE));
    expect(c.border, const Color(0xFF30406B));
    expect(c.primary, const Color(0xFFAABCFF));
    expect(c.onPrimary, const Color(0xFF0B1230));
    expect(c.legendBg, const Color(0xFF1D3066));
    expect(c.error, const Color(0xFFFF9AA9));
    expect(c.income, const Color(0xFF66E2B3));
    expect(c.favor, const Color(0xFF66E2B3));
    expect(c.withholdings, const Color(0xFFFFD081));
    expect(c.captureRing, const Color(0xFFEF482A));
    expect(c.heroBg, const Color(0xFF1B33A6));
    expect(c.heroMuted, const Color(0xFFDFE6FF));
    // Dark chart tones the spec leaves open (see cobalto.dart).
    expect(c.iva, const Color(0xFFAABCFF));
    expect(c.isr, const Color(0xFFE070B0));
    expect(c.expense, const Color(0xFFFF8F70));
  });

  // BRAND.md §09 (mobile type scale) and §11 (radii): hero = Financial
  // Amount XL, page = Screen Title, section = Section Title, title = Card
  // Title, input = Button, body = Body, help = Body Secondary, caption.
  test('Cobalto keeps the brand type scale and radii', () {
    for (final tokens in [cobalto.light, cobalto.dark]) {
      final t = tokens.typography;
      expect(t.hero, 36);
      expect(t.page, 30);
      expect(t.section, 22);
      expect(t.title, 18);
      expect(t.input, 16);
      expect(t.body, 16);
      expect(t.help, 14);
      expect(t.caption, 12);
      expect(tokens.radii.control, 12);
      expect(tokens.radii.button, 12);
      expect(tokens.radii.card, 16);
    }
  });

  group('chart series pass the dataviz color floor', () {
    final modes = {
      'light': confianzaSobria.light.colors,
      'dark': confianzaSobria.dark.colors,
      'cobalto light': cobalto.light.colors,
      'cobalto dark': cobalto.dark.colors,
    };
    for (final MapEntry(key: mode, value: c) in modes.entries) {
      test(mode, () {
        // Every pair that shares a chart: the tax stack (IVA, ISR,
        // withholdings) and the income/expense pair.
        final pairs = {
          'iva/isr': (c.iva, c.isr),
          'isr/withholdings': (c.isr, c.withholdings),
          'iva/withholdings': (c.iva, c.withholdings),
          'income/expense': (c.income, c.expense),
        };
        for (final MapEntry(key: name, value: (a, b)) in pairs.entries) {
          expect(
            normalDeltaE(a, b),
            greaterThanOrEqualTo(normalVisionFloor),
            reason: '$name normal vision',
          );
          expect(
            cvdDeltaE(a, b),
            greaterThanOrEqualTo(cvdTarget),
            reason: '$name protan/deutan',
          );
        }
        // Marks stay ≥ 3:1 on the selected month's column too.
        _expectContrast({
          for (final (name, mark) in [
            ('iva', c.iva),
            ('isr', c.isr),
            ('withholdings', c.withholdings),
            ('income', c.income),
            ('expense', c.expense),
          ])
            '$name/border': (mark, c.border),
        }, _nonTextMin);
      });
    }
  });

  testWidgets('Material secondary keeps AA text contrast in both modes', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      await pumpKontlaApp(tester, brightness: brightness);
      final scheme = _themeOfHome(tester).colorScheme;

      expect(
        _contrast(scheme.onSecondary, scheme.secondary),
        greaterThanOrEqualTo(_textMin),
        reason: brightness.name,
      );
    }
  });

  test('tokens interpolate for animated theme changes', () {
    final light = confianzaSobria.light;
    final dark = confianzaSobria.dark;

    expect(light.lerp(dark, 0).colors.primary, light.colors.primary);
    expect(light.lerp(dark, 1).colors.primary, dark.colors.primary);
    expect(light.lerp(null, 0.5), same(light));
  });
}

/// Answers the first fetch when the test completes `_answer`.
class _CompleterFlagsRepository extends FakeFlagsRepository {
  new(this._answer) : super(const {});

  final Completer<Set<AppModule>> _answer;

  @override
  Future<Set<AppModule>> fetchEnabled() => _answer.future;
}
