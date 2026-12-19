import 'dart:convert';

import 'package:control_contable/api/generated/api_client.dart';
import 'package:control_contable/api/generated/models/economic_activity_selection.dart';
import 'package:control_contable/core/network/api_failure.dart';
import 'package:control_contable/features/taxpayers/data/economic_activity_repository.dart';
import 'package:control_contable/features/taxpayers/data/taxpayers_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/recording_adapter.dart';

const String _taxpayerId = '0192f0c4-7b1e-7c3a-9d2e-6f1a2b3c4d5e';

const Map<String, Object?> _taxpayer = {
  'id': _taxpayerId,
  'person_type': 'fisica',
  'display_name': 'Ana',
  'rfc_masked': 'GOMA******AB6',
  'regimes': <Object?>[],
  'archived_at': null,
  'created_at': '2026-10-13T16:00:00Z',
  'economic_activity': {
    'code': '621',
    'sat_description': 'Servicios de diseño de sitios web',
    'label': 'Sitios web',
    'source': 'manual',
    'confirmed_at': '2026-12-18T18:00:00Z',
  },
};

/// LG-2.5: the activity calls over the generated client, checked on the
/// wire (no network: a recording adapter answers).
void main() {
  late RecordingAdapter adapter;
  late ApiClient client;

  setUp(() {
    adapter = RecordingAdapter();
    client = ApiClient(
      Dio(BaseOptions(baseUrl: 'https://api.test'))
        ..httpClientAdapter = adapter,
    );
  });

  Map<String, Object?> sentBody() =>
      jsonDecode(jsonEncode(adapter.requests.single.data))
          as Map<String, Object?>;

  group('ApiEconomicActivityRepository', () {
    late ApiEconomicActivityRepository repository;

    setUp(() => repository = ApiEconomicActivityRepository(client));

    test('search sends q, cursor and limit and reads the page', () async {
      adapter.reply('/v1/economic-activities', (
        status: 200,
        body: {
          'items': [
            {
              'code': '621',
              'description': 'Servicios de diseño de sitios web',
              'group': 'Servicios',
              'subgroup': 'Profesionales',
            },
          ],
          'next_cursor': 'c2',
        },
      ));

      final page = await repository.search(query: 'diseño', cursor: 'c1');

      final request = adapter.requests.single;
      expect(request.method, 'GET');
      expect(request.queryParameters, {
        'q': 'diseño',
        'cursor': 'c1',
        'limit': 20,
      });
      expect(page.items.single.code, '621');
      expect(page.nextCursor, 'c2');
    });

    test('an empty query sends no q', () async {
      adapter.reply('/v1/economic-activities', (
        status: 200,
        body: {'items': <Object?>[], 'next_cursor': null},
      ));

      await repository.search(query: '');

      expect(adapter.requests.single.queryParameters, {'limit': 20});
    });

    test('a search failure is an ApiFailure', () async {
      adapter.reply('/v1/economic-activities', (
        status: 404,
        body: {
          'error': {'code': 'not_found', 'message': 'x', 'request_id': 'r'},
        },
      ));

      expect(
        await failureOf(() => repository.search(query: '')),
        isA<ApiNotFound>(),
      );
    });

    test('suggest posts the description with the Idempotency-Key', () async {
      adapter.reply('/v1/economic-activity-suggestions', (
        status: 200,
        body: {
          'suggestions': [
            {
              'code': '621',
              'sat_description': 'Servicios de diseño de sitios web',
              'label': 'Sitios web',
              'confidence': 0.9,
            },
          ],
        },
      ));

      final suggestions = await repository.suggest(
        description: 'Diseño web',
        idempotencyKey: 'key-1',
      );

      final request = adapter.requests.single;
      expect(request.method, 'POST');
      expect(request.headers['Idempotency-Key'], 'key-1');
      expect(sentBody(), {'description': 'Diseño web'});
      expect(suggestions.single.label, 'Sitios web');
    });
  });

  group('ApiTaxpayersRepository.updateActivity', () {
    late ApiTaxpayersRepository repository;

    setUp(() {
      repository = ApiTaxpayersRepository(client.taxpayers, client.taxEngine);
      adapter.reply('/v1/taxpayers/$_taxpayerId', (
        status: 200,
        body: _taxpayer,
      ));
    });

    test('a selection is PATCHed as exactly {economic_activity: {code, '
        'label}}', () async {
      final updated = await repository.updateActivity(
        taxpayerId: _taxpayerId,
        activity: const EconomicActivitySelection(
          code: '621',
          label: 'Sitios web',
        ),
      );

      expect(adapter.requests.single.method, 'PATCH');
      expect(sentBody(), {
        'economic_activity': {'code': '621', 'label': 'Sitios web'},
      });
      expect(updated.economicActivity?.code, '621');
    });

    test('"Quitar" PATCHes exactly {economic_activity: null}', () async {
      await repository.updateActivity(taxpayerId: _taxpayerId, activity: null);

      expect(adapter.requests.single.method, 'PATCH');
      expect(sentBody(), {'economic_activity': null});
    });
  });
}
