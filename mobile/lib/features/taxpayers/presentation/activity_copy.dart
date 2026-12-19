import 'package:control_contable/core/forms/field_error.dart';
import 'package:control_contable/features/taxpayers/application/activity_catalog_search.dart';
import 'package:control_contable/features/taxpayers/application/activity_suggestion.dart';
import 'package:control_contable/features/taxpayers/domain/activity_text.dart';
import 'package:control_contable/l10n/app_localizations.dart';

/// Seconds in a minute, for the `Retry-After` copy.
const int _secondsPerMinute = 60;

/// A `Retry-After` [wait] in words: seconds under a minute, else whole
/// minutes rounded up.
String describeWait(Duration wait, AppLocalizations l10n) {
  final seconds = wait.inSeconds;
  if (seconds < _secondsPerMinute) return l10n.activityWaitSeconds(seconds);
  final minutes = (seconds / _secondsPerMinute).ceil();
  return l10n.activityWaitMinutes(minutes);
}

/// What the Giro step says when "Sugerir con IA" failed with [failure].
String describeSuggestionFailure(
  ActivitySuggestionFailure failure,
  Duration? wait,
  AppLocalizations l10n,
) {
  final waitText = describeWait(wait ?? Duration.zero, l10n);
  return switch (failure) {
    ActivitySuggestionFailure.tooShort => l10n.activityErrorTooShort,
    ActivitySuggestionFailure.noMatch => l10n.activityErrorNoMatch,
    ActivitySuggestionFailure.invalidDescription => l10n.activityErrorInvalid,
    ActivitySuggestionFailure.alreadyProcessed =>
      l10n.activityErrorAlreadyProcessed,
    ActivitySuggestionFailure.rateLimited => l10n.activityErrorRateLimited(
      waitText,
    ),
    ActivitySuggestionFailure.quotaExhausted => l10n.activityErrorQuota(
      waitText,
    ),
    ActivitySuggestionFailure.consentSaveFailed =>
      l10n.activityErrorConsentSave,
    ActivitySuggestionFailure.serviceUnavailable =>
      l10n.activityErrorUnavailable,
    ActivitySuggestionFailure.connectionFailed => l10n.activityOffline,
    ActivitySuggestionFailure.unexpected => l10n.activityErrorUnexpected,
  };
}

/// What the catalog picker says when a page failed with [failure].
String describeSearchFailure(
  ActivitySearchFailure failure,
  Duration? wait,
  AppLocalizations l10n,
) => switch (failure) {
  ActivitySearchFailure.offline => l10n.activityOffline,
  ActivitySearchFailure.rateLimited => l10n.activityPickerRateLimited(
    describeWait(wait ?? const Duration(minutes: 1), l10n),
  ),
  ActivitySearchFailure.unexpected => l10n.activityPickerFailed,
};

/// The client check of the short label: required, at most 80 code points
/// once on one line (the server decides).
FieldError? checkActivityLabel(String value, AppLocalizations l10n) {
  final label = singleLine(value);
  if (label.isEmpty) return const MissingValue();
  if (label.runes.length > activityLabelMaxLength) {
    return CustomFieldError(l10n.activityLabelTooLong);
  }
  return null;
}
