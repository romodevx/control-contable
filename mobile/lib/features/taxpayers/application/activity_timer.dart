import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Starts a one-shot timer (the debounce of the catalog search, the wait
/// after a `429`). Injected so tests fire it by hand.
typedef StartTimer = Timer Function(Duration duration, void Function() run);

/// The real [StartTimer] (`Timer.new`; widget tests run it on fake time).
final activityTimerProvider = Provider<StartTimer>(
  (ref) => Timer.new,
  name: 'activityTimerProvider',
);
