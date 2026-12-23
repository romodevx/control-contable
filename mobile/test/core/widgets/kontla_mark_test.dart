import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kontla/core/widgets/kontla_mark.dart';

Widget _host(
  Widget child, {
  bool disableAnimations = false,
  Brightness brightness = Brightness.light,
}) => MaterialApp(
  theme: ThemeData(brightness: brightness),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: disableAnimations),
    child: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  group('KontlaMark', () {
    test(
      'draws the four facets of the kit symbol (01-Pliegue) in its colors',
      () {
        // docs/design/kit/01-Pliegue/Simbolo-color.svg
        expect(kontlaMarkFacets, hasLength(4));
        expect(kontlaMarkViewBox, const Rect.fromLTWH(-5, -5, 110, 110));
        expect(KontlaMarkColors.cobalt, const Color(0xFF2340C8));
        expect(KontlaMarkColors.indigoShade, const Color(0xFF14267F));
        expect(KontlaMarkColors.cobaltShade, const Color(0xFF1934AD));
        expect(KontlaMarkColors.vermillion, const Color(0xFFEF482A));
        expect(kontlaMarkFacets.first.color, KontlaMarkColors.cobalt);
        expect(kontlaMarkFacets.last.color, KontlaMarkColors.vermillion);
        final bounds = kontlaMarkFacets.first.outline().getBounds();
        expect(bounds, const Rect.fromLTRB(0, 1, 99, 99));
      },
    );

    testWidgets('is one image read out as its label, at the given size', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(const KontlaMark(size: 48, semanticLabel: 'Kontla')),
      );

      expect(find.bySemanticsLabel('Kontla'), findsOneWidget);
      expect(tester.getSize(find.byType(KontlaMark)), const Size(48, 48));
    });
  });

  group('KontlaMark on dark', () {
    test('is the kit white version: a white body, no inner faces', () {
      expect(kontlaMarkColorFor(0, Brightness.dark), const Color(0xFFFFFFFF));
      for (var i = 1; i < kontlaMarkFacets.length; i++) {
        expect(kontlaMarkColorFor(i, Brightness.dark), isNull);
      }
      for (var i = 0; i < kontlaMarkFacets.length; i++) {
        expect(
          kontlaMarkColorFor(i, Brightness.light),
          kontlaMarkFacets[i].color,
        );
      }
    });

    testWidgets('follows the theme brightness', (tester) async {
      await tester.pumpWidget(
        _host(const KontlaMark(size: 48), brightness: Brightness.dark),
      );
      final paint = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(KontlaMark),
          matching: find.byType(CustomPaint),
        ),
      );
      expect(paint.painter, isNotNull);
      expect(
        (paint.painter! as dynamic).brightness as Brightness,
        Brightness.dark,
      );
    });
  });

  group('KontlaMarkLoader', () {
    testWidgets('stops its ticker when it leaves the tree', (tester) async {
      await tester.pumpWidget(_host(const KontlaMarkLoader(size: 96)));
      expect(tester.hasRunningAnimations, isTrue);

      await tester.pumpWidget(_host(const SizedBox()));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('unfolds and refolds in a loop', (tester) async {
      await tester.pumpWidget(_host(const KontlaMarkLoader(size: 96)));

      expect(tester.hasRunningAnimations, isTrue);
      await tester.pump(KontlaMarkLoader.cycle ~/ 2);
      await tester.pump(KontlaMarkLoader.cycle);
      expect(tester.hasRunningAnimations, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('stands still, fully drawn, under reduced motion', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(const KontlaMarkLoader(size: 96), disableAnimations: true),
      );

      expect(tester.hasRunningAnimations, isFalse);
      expect(find.byType(KontlaMark), findsOneWidget);
    });

    test('the fold-away moves the K as one piece, after the hold', () {
      expect(KontlaMarkLoader.isRefolding(0.6), isFalse);
      expect(KontlaMarkLoader.isRefolding(0.85), isTrue);
      final shares = {
        for (var i = 0; i < kontlaMarkFacets.length; i++)
          KontlaMarkLoader.facetProgress(i, 0.85),
      };
      expect(shares, hasLength(1));
    });

    test('every facet is fully unfolded mid-cycle and hidden at the start', () {
      expect(KontlaMarkLoader.facetProgress(0, 0), 0);
      for (var i = 0; i < kontlaMarkFacets.length; i++) {
        expect(KontlaMarkLoader.facetProgress(i, 0.6), closeTo(1, 0.001));
      }
    });
  });
}
