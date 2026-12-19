import 'dart:async';

import 'package:control_contable/api/generated/models/economic_activity.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/features/taxpayers/application/activity_timer.dart';
import 'package:control_contable/features/taxpayers/data/economic_activity_repository.dart';
import 'package:control_contable/features/taxpayers/domain/activity_text.dart';
import 'package:flutter/foundation.dart';

/// Pause after the last keystroke before the catalog is searched.
const Duration activitySearchDebounce = Duration(milliseconds: 350);

/// Rows per catalog page.
const int activityPageSize = 20;

/// Where the catalog search is.
enum ActivitySearchStatus {
  /// Nothing asked yet.
  idle,

  /// The first page of the query is loading.
  loading,

  /// The rows of the query are shown.
  ready,

  /// The last request failed ([ActivityCatalogSearch.failure]).
  failed,
}

/// Why a catalog request failed, in the terms the picker shows.
enum ActivitySearchFailure {
  /// The server could not be reached.
  offline,

  /// `429`: wait [ActivityCatalogSearch.retryAfter].
  rateLimited,

  /// Anything else (a `404` when the module went off included).
  unexpected,
}

/// The SAT catalog picker's search (LG-2.5): typing is debounced
/// ([activitySearchDebounce]), the query is sent on one line (at most
/// [activityQueryMaxLength] characters), and "Ver más" follows the opaque
/// cursor. An answer for an older query is dropped.
class ActivityCatalogSearch extends ChangeNotifier {
  /// A search over [repository]; `startTimer` runs the debounce.
  new({required this.repository, this._startTimer = Timer.new});

  /// The catalog.
  final EconomicActivityRepository repository;
  final StartTimer _startTimer;

  /// Where the search is.
  ActivitySearchStatus status = ActivitySearchStatus.idle;

  /// Why the last request failed, while [status] is `failed`.
  ActivitySearchFailure? failure;

  /// The server's wait after a `429`, when it said.
  Duration? retryAfter;

  String _query = '';
  List<EconomicActivity> _items = const [];
  String? _nextCursor;
  bool _loadingMore = false;
  bool _failedOnMore = false;
  Timer? _debounce;
  int _generation = 0;
  bool _disposed = false;

  /// The query the rows answer (as sent).
  String get query => _query;

  /// The rows loaded so far, in catalog order.
  List<EconomicActivity> get items => _items;

  /// Whether another page exists ("Ver más").
  bool get hasMore => _nextCursor != null;

  /// Whether the next page is loading.
  bool get loadingMore => _loadingMore;

  /// Loads the first page of the whole catalog.
  Future<void> start() => _loadFirst('');

  /// Searches [text] after the debounce pause; the same query as shown
  /// asks nothing.
  void search(String text) {
    final query = clampCodePoints(singleLine(text), activityQueryMaxLength);
    _debounce?.cancel();
    if (query == _query && status != ActivitySearchStatus.failed) return;
    _debounce = _startTimer(
      activitySearchDebounce,
      () => unawaited(_loadFirst(query)),
    );
  }

  /// Appends the next page.
  Future<void> loadMore() async {
    final cursor = _nextCursor;
    if (cursor == null || _loadingMore) return;
    final generation = _generation;
    _loadingMore = true;
    _failedOnMore = false;
    _notify();
    try {
      final page = await repository.search(
        query: _query,
        cursor: cursor,
        limit: activityPageSize,
      );
      if (generation != _generation || _disposed) return;
      _items = [..._items, ...page.items];
      _nextCursor = page.nextCursor;
      status = ActivitySearchStatus.ready;
      failure = null;
    } on ApiFailure catch (error) {
      if (generation != _generation || _disposed) return;
      _failedOnMore = true;
      _fail(error);
    } finally {
      if (generation == _generation) _loadingMore = false;
      _notify();
    }
  }

  /// Repeats the request that failed (the first page or the next one).
  Future<void> retry() =>
      _failedOnMore ? loadMore() : _loadFirst(_query, force: true);

  Future<void> _loadFirst(String query, {bool force = false}) async {
    if (_disposed) return;
    if (!force && query == _query && status == ActivitySearchStatus.ready) {
      return;
    }
    final generation = ++_generation;
    _query = query;
    _items = const [];
    _nextCursor = null;
    _loadingMore = false;
    _failedOnMore = false;
    status = ActivitySearchStatus.loading;
    failure = null;
    retryAfter = null;
    _notify();
    try {
      final page = await repository.search(
        query: query,
        limit: activityPageSize,
      );
      if (generation != _generation || _disposed) return;
      _items = page.items;
      _nextCursor = page.nextCursor;
      status = ActivitySearchStatus.ready;
    } on ApiFailure catch (error) {
      if (generation != _generation || _disposed) return;
      _fail(error);
    }
    _notify();
  }

  void _fail(ApiFailure error) {
    status = ActivitySearchStatus.failed;
    failure = switch (error) {
      ApiUnreachable() => ActivitySearchFailure.offline,
      ApiRateLimited() => ActivitySearchFailure.rateLimited,
      _ => ActivitySearchFailure.unexpected,
    };
    retryAfter = error is ApiRateLimited ? error.retryAfter : null;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    super.dispose();
  }
}
