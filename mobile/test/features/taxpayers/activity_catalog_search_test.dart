import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/features/taxpayers/application/activity_catalog_search.dart';
import 'package:flutter_test/flutter_test.dart';

import 'activity_fakes.dart';

/// LG-2.5: the SAT catalog picker's search (`GET /v1/economic-activities`):
/// debounced typing, cursor pagination ("Ver más") and its failures.
void main() {
  late FakeEconomicActivityRepository repository;
  late FakeTimers timers;
  late ActivityCatalogSearch search;

  setUp(() {
    repository = FakeEconomicActivityRepository();
    timers = FakeTimers();
    search = ActivityCatalogSearch(
      repository: repository,
      startTimer: timers.start,
    );
    addTearDown(search.dispose);
  });

  test('start loads the first page of the whole catalog at once', () async {
    await search.start();

    expect(repository.searches, [
      (query: '', cursor: null, limit: activityPageSize),
    ]);
    expect(search.status, ActivitySearchStatus.ready);
    expect(search.items, [webDesign, graphicDesign]);
    expect(search.hasMore, isTrue);
  });

  test('typing is debounced: one request after the pause, with the last '
      'text', () async {
    await search.start();
    repository.searches.clear();

    search
      ..search('dis')
      ..search('diseño');
    expect(repository.searches, isEmpty, reason: 'nothing before the pause');
    expect(timers.started.map((t) => t.duration).toSet(), {
      activitySearchDebounce,
    });
    expect(timers.pending, hasLength(1), reason: 'the first one cancelled');

    timers.fireAll();
    await pumpEventQueue();

    expect(repository.searches, [
      (query: 'diseño', cursor: null, limit: activityPageSize),
    ]);
    expect(search.query, 'diseño');
  });

  test('the query goes out on one line, at most 80 characters', () async {
    search.search('pan\ny  pasteles ${'x' * 100}');
    timers.fireAll();
    await pumpEventQueue();

    final sent = repository.searches.single.query;
    expect(sent, startsWith('pan y pasteles x'));
    expect(sent.runes.length, 80);
  });

  test('the same text again asks nothing', () async {
    await search.start();
    repository.searches.clear();

    search.search('  ');
    expect(timers.pending, isEmpty);
    expect(repository.searches, isEmpty);
  });

  test('"Ver más" appends the next page with the cursor', () async {
    await search.start();

    await search.loadMore();

    expect(repository.searches.last, (
      query: '',
      cursor: secondPageCursor,
      limit: activityPageSize,
    ));
    expect(search.items, [webDesign, graphicDesign, bakery]);
    expect(search.hasMore, isFalse);
  });

  test('a new query starts over from the first page', () async {
    await search.start();
    await search.loadMore();

    search.search('pan');
    timers.fireAll();
    await pumpEventQueue();

    expect(repository.searches.last.cursor, isNull);
    expect(search.items, isEmpty, reason: 'only page 1 is filtered');
  });

  test('offline: the failure is kept and retry loads again', () async {
    repository.searchFailures.add(const ApiUnreachable());

    await search.start();

    expect(search.status, ActivitySearchStatus.failed);
    expect(search.failure, ActivitySearchFailure.offline);

    await search.retry();
    expect(search.status, ActivitySearchStatus.ready);
    expect(search.items, isNotEmpty);
  });

  test('429 keeps the server wait', () async {
    repository.searchFailures.add(const ApiRateLimited(Duration(seconds: 30)));

    await search.start();

    expect(search.failure, ActivitySearchFailure.rateLimited);
    expect(search.retryAfter, const Duration(seconds: 30));
  });

  test(
    'a failed "Ver más" keeps the loaded rows and retries the page',
    () async {
      await search.start();
      repository.searchFailures.add(const ApiUnexpected());

      await search.loadMore();

      expect(search.failure, ActivitySearchFailure.unexpected);
      expect(search.items, [webDesign, graphicDesign]);

      await search.retry();
      expect(repository.searches.last.cursor, secondPageCursor);
      expect(search.items, [webDesign, graphicDesign, bakery]);
    },
  );

  test('an answer for an older query is dropped', () async {
    search.search('web');
    timers.fireAll();
    search.search('pan');
    timers.fireAll();
    await pumpEventQueue();

    expect(search.query, 'pan');
    expect(search.items, isEmpty);
  });
}
