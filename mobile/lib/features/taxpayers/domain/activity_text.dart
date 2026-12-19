/// Text rules of the taxpayer's economic activity (LG-2.5, ADR-0017): the
/// giro description sent for AI suggestions, the catalog query, and the
/// short label the user confirms.
library;

/// Shortest description the suggestion endpoint accepts (characters).
const int activityDescriptionMinLength = 3;

/// Longest description the suggestion endpoint accepts (characters).
const int activityDescriptionMaxLength = 300;

/// Longest confirmed label (`EconomicActivitySelection.label`).
const int activityLabelMaxLength = 80;

/// Longest catalog query (`GET /v1/economic-activities?q=`).
const int activityQueryMaxLength = 80;

/// Control (Cc), format (Cf: zero-width, bidi, soft hyphen, BOM), line and
/// paragraph separators: the server answers `400` to any of them
/// (`invisible_characters`), line breaks included.
final RegExp _invisible = RegExp(
  '[\u0000-\u001f\u007f-\u009f\u00ad\u061c\u180e\u200b-\u200f'
  '\u2028-\u202e\u2060-\u206f\ufeff\ufff9-\ufffb]',
);

final RegExp _spaces = RegExp(r'\s+');

/// [raw] on one line: every invisible character (line breaks and tabs
/// included) becomes a space, runs of spaces collapse, ends are trimmed.
String singleLine(String raw) =>
    raw.replaceAll(_invisible, ' ').replaceAll(_spaces, ' ').trim();

/// [text] cut to at most [max] Unicode code points (what the server
/// counts), never splitting a surrogate pair.
String clampCodePoints(String text, int max) {
  final runes = text.runes;
  if (runes.length <= max) return text;
  return String.fromCharCodes(runes.take(max));
}

/// The label a SAT description starts as, for the user to confirm: on one
/// line and, when longer than [activityLabelMaxLength], cut at the last
/// whole word that fits (or at the limit when one word is longer).
String defaultActivityLabel(String satDescription) {
  final line = singleLine(satDescription);
  final clamped = clampCodePoints(line, activityLabelMaxLength);
  if (clamped == line) return line;
  final lastSpace = clamped.lastIndexOf(' ');
  return lastSpace > 0 ? clamped.substring(0, lastSpace).trim() : clamped;
}
