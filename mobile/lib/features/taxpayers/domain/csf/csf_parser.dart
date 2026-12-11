import 'package:control_contable/api/generated/models/person_type.dart';
import 'package:control_contable/features/taxpayers/domain/csf/csf_data.dart';
import 'package:control_contable/features/taxpayers/domain/csf/sat_regime_names.dart';
import 'package:control_contable/features/taxpayers/domain/rfc.dart';

/// Why a text could not be read as a CSF.
enum CsfParseFailure {
  /// The PDF had no text layer (a scanned image).
  noText,

  /// The text is not a Constancia de Situación Fiscal.
  notACsf,

  /// The RFC on the CSF does not pass the client's RFC rules.
  invalidRfc,
}

/// The outcome of [parseCsfText].
sealed class CsfParseResult {
  const new();
}

/// The CSF was read. [unknownRegimeNames] lists in-force regimes whose
/// description the app does not know (shown as "no soportado todavía").
final class CsfParsed extends CsfParseResult {
  /// Creates a successful result.
  const new(this.data, this.unknownRegimeNames);

  /// The fields that pre-fill the form.
  final CsfData data;

  /// In-force regime descriptions with no known SAT key.
  final List<String> unknownRegimeNames;
}

/// The text could not be read as a CSF.
final class CsfNotRecognized extends CsfParseResult {
  /// Creates a failed result.
  const new(this.reason);

  /// Why it failed.
  final CsfParseFailure reason;
}

/// The longest display name the API accepts (`TaxpayerCreate.display_name`).
const int _maxDisplayNameLength = 80;

const String _csfTitle = 'CONSTANCIA DE SITUACION FISCAL';
const String _regimesHeader = 'REGIMENES:';
const String _obligationsHeader = 'OBLIGACIONES:';
const String _columnsHeaderMarker = 'FECHA INICIO';
const String _pageFooterPrefix = 'PAGINA ';

/// Column titles PDFium returns as lines of their own.
const Set<String> _columnHeaders = {'REGIMEN', 'FECHA FIN'};

/// A layout column break: three or more spaces.
final RegExp _columnBreak = RegExp(r'\s{3,}');
final RegExp _whitespace = RegExp(r'\s+');
final RegExp _date = RegExp(r'(\d{2})/(\d{2})/(\d{4})');
final RegExp _rfcLabel = RegExp(r'^\s*RFC:\s*(\S+)', multiLine: true);
final RegExp _idCifLabel = RegExp(r'idCIF:\s*(\d+)');

/// Reads the text extracted from a CSF PDF. Label-based (never by position),
/// so the old and new CSF layouts and line wrapping both work.
///
/// O(n) time and space in the length of [text].
CsfParseResult parseCsfText(String text) {
  if (text.trim().isEmpty) {
    return const CsfNotRecognized(CsfParseFailure.noText);
  }
  final rfcMatch = _rfcLabel.firstMatch(text);
  if (!normalizeSatText(text).contains(_csfTitle) || rfcMatch == null) {
    return const CsfNotRecognized(CsfParseFailure.notACsf);
  }
  final rfc = normalizeRfc(rfcMatch[1]!);
  final personType = _personTypeOf(rfc);
  if (personType == null || checkRfc(rfc, personType) != null) {
    return const CsfNotRecognized(CsfParseFailure.invalidRfc);
  }
  final lines = text.split('\n');
  final regimes = <CsfRegime>[];
  final unknown = <String>[];
  for (final row in _regimeRows(lines)) {
    final code = satRegimeCodeFor(row.name);
    if (code == null) {
      unknown.add(row.name);
    } else {
      regimes.add(
        CsfRegime(code: code, satName: row.name, startDate: row.startDate),
      );
    }
  }
  return CsfParsed(
    CsfData(
      rfc: rfc,
      personType: personType,
      displayName: _truncate(_displayName(lines, personType)),
      idCif: _idCifLabel.firstMatch(text)?[1],
      regimes: regimes,
    ),
    unknown,
  );
}

PersonType? _personTypeOf(String rfc) => switch (rfc.runes.length) {
  13 => PersonType.fisica,
  12 => PersonType.moral,
  _ => null,
};

String _displayName(List<String> lines, PersonType personType) {
  if (personType == PersonType.moral) {
    return _labelValue(lines, 'DENOMINACION/RAZON SOCIAL:') ?? '';
  }
  return [
    _labelValue(lines, 'NOMBRE (S):'),
    _labelValue(lines, 'PRIMER APELLIDO:'),
    _labelValue(lines, 'SEGUNDO APELLIDO:'),
  ].whereType<String>().where((part) => part.isNotEmpty).join(' ');
}

/// The value after [label] on the first line that starts with it, up to the
/// next layout column. Without layout (PDFium's plain text) the value sits
/// on the next non-blank line, unless that line is another label.
/// [label] is in [normalizeSatText] form.
String? _labelValue(List<String> lines, String label) {
  for (var i = 0; i < lines.length; i++) {
    final trimmed = lines[i].trimLeft();
    if (!normalizeSatText(trimmed).startsWith(label)) continue;
    final colon = trimmed.indexOf(':');
    final sameLine = trimmed
        .substring(colon + 1)
        .trim()
        .split(_columnBreak)
        .first;
    if (sameLine.isNotEmpty) return sameLine;
    final next = lines
        .skip(i + 1)
        .map((line) => line.trim())
        .firstWhere((line) => line.isNotEmpty, orElse: () => '');
    return next.contains(':') ? null : next;
  }
  return null;
}

String _truncate(String name) {
  final runes = name.runes;
  if (runes.length <= _maxDisplayNameLength) return name;
  return String.fromCharCodes(runes.take(_maxDisplayNameLength)).trim();
}

typedef _RegimeRow = ({String name, DateTime? startDate});

/// In-force rows of the "Regímenes:" table. Lines without a date build up
/// the name (a wrapped name, or PDFium's one-cell-per-line text). A row
/// with two dates, or a date line right after a row's own date, carries a
/// Fecha Fin: that regime ended and is dropped.
List<_RegimeRow> _regimeRows(List<String> lines) {
  final start = lines.indexWhere(
    (line) => normalizeSatText(line) == _regimesHeader,
  );
  if (start < 0) return const [];
  final rows = <_RegimeRow>[];
  var pending = '';
  var lastRowOpen = false;
  for (final line in lines.skip(start + 1)) {
    final normalized = normalizeSatText(line);
    if (normalized.startsWith(_obligationsHeader)) break;
    if (_isNoise(normalized)) continue;
    final dates = _date.allMatches(line).toList();
    if (dates.isEmpty) {
      pending = '$pending ${line.trim()}';
      lastRowOpen = false;
      continue;
    }
    final name = '$pending ${line.substring(0, dates.first.start)}'
        .replaceAll(_whitespace, ' ')
        .trim();
    pending = '';
    if (name.isEmpty) {
      if (lastRowOpen) rows.removeLast();
      lastRowOpen = false;
      continue;
    }
    lastRowOpen = dates.length == 1;
    if (lastRowOpen) {
      rows.add((name: name, startDate: _dateOf(dates.first)));
    }
  }
  return rows;
}

bool _isNoise(String normalized) =>
    normalized.isEmpty ||
    _columnHeaders.contains(normalized) ||
    normalized.contains(_columnsHeaderMarker) ||
    normalized.startsWith(_pageFooterPrefix);

DateTime? _dateOf(RegExpMatch match) {
  final day = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final year = int.parse(match[3]!);
  final date = DateTime.utc(year, month, day);
  final isReal = date.day == day && date.month == month;
  return isReal ? date : null;
}
