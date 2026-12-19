import 'package:control_contable/features/taxpayers/domain/activity_text.dart';
import 'package:control_contable/features/taxpayers/domain/chosen_activity.dart';
import 'package:flutter_test/flutter_test.dart';

/// LG-2.5: the giro description goes out on one line (the server answers
/// `400` to control characters, line breaks included), and the short label
/// a user confirms stays within 80 code points.
void main() {
  group('singleLine', () {
    test('line breaks and tabs become one space; ends are trimmed', () {
      expect(
        singleLine('  Diseño gráfico\r\npara\tnegocios\n'),
        'Diseño gráfico para negocios',
      );
    });

    test('control, zero-width, bidi and separator characters go', () {
      expect(
        singleLine(
          [
            'Web\u0000 de\u200b\u200d',
            'sitios\u202e\u2066\u00ad\ufeff\u2028y\u2029apps\u0085',
          ].join(' '),
        ),
        'Web de sitios y apps',
      );
    });

    test('plain text, accents and ñ stay as typed', () {
      expect(singleLine('Diseño y señalética'), 'Diseño y señalética');
    });
  });

  group('defaultActivityLabel', () {
    test('a short SAT description is the label as is', () {
      expect(
        defaultActivityLabel('Servicios profesionales y técnicos'),
        'Servicios profesionales y técnicos',
      );
    });

    test('a long one is cut at a word within 80 code points', () {
      final long = List.filled(30, 'actividad').join(' ');
      final label = defaultActivityLabel(long);

      expect(label.runes.length, lessThanOrEqualTo(activityLabelMaxLength));
      expect(label, endsWith('actividad'));
      expect(long, startsWith(label));
    });

    test('one long word is cut at 80 code points', () {
      final word = 'á' * 120;

      expect(defaultActivityLabel(word).runes.length, activityLabelMaxLength);
    });
  });

  group('ChosenActivity', () {
    test('its selection is the code and the cleaned label, nothing else', () {
      const chosen = ChosenActivity(
        code: '621',
        satDescription: 'Servicios profesionales y técnicos',
        label: '  Desarrollo\nweb ',
      );

      expect(chosen.selection.toJson(), {
        'code': '621',
        'label': 'Desarrollo web',
      });
    });

    test('withLabel keeps the code and the SAT description', () {
      const chosen = ChosenActivity(
        code: '621',
        satDescription: 'Servicios',
        label: 'A',
      );

      expect(
        chosen.withLabel('B'),
        const ChosenActivity(
          code: '621',
          satDescription: 'Servicios',
          label: 'B',
        ),
      );
    });
  });
}
