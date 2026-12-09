import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/diver_context.dart';
import 'package:submersion/features/agent_access/data/records/record_catalog.dart';
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/tools/fetch_conditions_tool.dart';
import 'package:submersion/features/agent_access/data/writes/write_applier.dart';
import 'package:submersion/features/agent_access/data/writes/write_catalog.dart';
import 'package:submersion/features/agent_access/data/writes/write_plan_store.dart';
import 'package:submersion/features/agent_access/data/writes/write_planner.dart';
import 'package:submersion/features/agent_access/domain/agent_tool.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/agent_access/domain/write_confirmer.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/weather/data/services/bulk_conditions_service.dart';
import 'package:submersion/features/weather/data/services/weather_service.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';

class _Allow implements WriteConfirmer {
  @override
  Future<bool> confirm(WriteConfirmation request) async => true;
}

/// An archive day at the test dives' place: the same values every hour.
String _payload() {
  final times = [
    for (var h = 0; h < 24; h++)
      '2024-06-15T${h.toString().padLeft(2, '0')}:00',
  ];
  return jsonEncode({
    'hourly': {
      'time': times,
      'temperature_2m': [for (var _ in times) 27.0],
      'relative_humidity_2m': [for (var _ in times) 70.0],
      'precipitation': [for (var _ in times) 0.0],
      'cloud_cover': [for (var _ in times) 10.0],
      'wind_speed_10m': [for (var _ in times) 18.0],
      'wind_direction_10m': [for (var _ in times) 90.0],
      'surface_pressure': [for (var _ in times) 1013.0],
      'weathercode': [for (var _ in times) 0],
    },
  });
}

/// The agent's conditions fetch: the app's fetch, written as a plan the
/// diver allows and the change log can revert.
void main() {
  late AppDatabase db;
  late WriteCatalog writes;
  late WritePlanStore store;
  late List<Uri> requests;
  late http.Response Function() respond;
  late FetchConditionsTool tool;
  final fetchedAt = DateTime.utc(2026, 12, 9, 8);
  final diveTime = DateTime.utc(2024, 6, 15, 10).millisecondsSinceEpoch;

  AgentToolContext ctx() => AgentToolContext(db: db, clientName: 'Test');

  Future<void> site(String id, {bool located = true}) => db
      .into(db.diveSites)
      .insert(
        DiveSitesCompanion.insert(
          id: id,
          name: 'Site $id',
          createdAt: kSeedTime,
          updatedAt: kSeedTime,
          diverId: const Value(kDiverA),
          latitude: Value(located ? 12.1 : null),
          longitude: Value(located ? -68.2 : null),
        ),
      );

  Future<void> dive(
    String id, {
    String? siteId = 's1',
    String diverId = kDiverA,
    bool planned = false,
    DivesCompanion weather = const DivesCompanion(),
  }) => db
      .into(db.dives)
      .insert(
        DivesCompanion.insert(
          id: id,
          diverId: Value(diverId),
          diveDateTime: diveTime,
          entryTime: Value(diveTime),
          createdAt: kSeedTime,
          updatedAt: kSeedTime,
          siteId: Value(siteId),
          isPlanned: Value(planned),
          windSpeed: weather.windSpeed,
          windDirection: weather.windDirection,
          cloudCover: weather.cloudCover,
          precipitation: weather.precipitation,
          humidity: weather.humidity,
          weatherCode: weather.weatherCode,
          airTemp: weather.airTemp,
          surfacePressure: weather.surfacePressure,
          weatherSource: weather.weatherSource,
          weatherDescription: weather.weatherDescription,
        ),
      );

  /// Every weather column set, by hand.
  const complete = DivesCompanion(
    windSpeed: Value(2.0),
    windDirection: Value('north'),
    cloudCover: Value('overcast'),
    precipitation: Value('rain'),
    humidity: Value(90.0),
    weatherCode: Value(61),
    airTemp: Value(19.0),
    surfacePressure: Value(1.0),
    weatherSource: Value('manual'),
    weatherDescription: Value('Grey and wet'),
  );

  Future<Dive> row(String id) =>
      (db.select(db.dives)..where((d) => d.id.equals(id))).getSingle();

  Future<WriteResult> apply(Map<String, Object?> out) => WriteApplier(
    catalog: writes,
    changeLog: ChangeLogRepository(),
    confirmer: _Allow(),
    confirmEnabled: () => false,
    afterDiveWrites: (_) {},
  ).apply(db, store.take(out['plan_id']! as String));

  Future<void> revert(WriteResult result) async {
    final service = ChangeLogRevertService(afterDiveWrites: (_) {});
    await service.execute(
      await service.planOperation(result.operations.single.operationId),
    );
  }

  Map<String, Object?> fetchOf(Map<String, Object?> out) =>
      out['fetch']! as Map<String, Object?>;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    await seedTwoDivers(db);
    await site('s1');
    requests = [];
    respond = () => http.Response(_payload(), 200);
    final repositories = RecordRepositories();
    writes = WriteCatalog(repositories);
    store = WritePlanStore();
    tool = FetchConditionsTool(
      loader: DiverContextLoader(
        db: () => db,
        divers: DiverRepository(),
        settings: DiverSettingsRepository(),
        localeTag: 'en',
        activeDiverId: () async => kDiverA,
      ),
      planner: WritePlanner(
        writes: writes,
        records: RecordCatalog(repositories),
      ),
      store: store,
      conditions: BulkConditionsService(
        diveRepository: DiveRepository(),
        weatherService: WeatherService(
          client: MockClient((request) async {
            requests.add(request.url);
            return respond();
          }),
        ),
        requestDelay: Duration.zero,
      ),
      clock: () => fetchedAt,
    );
  });

  tearDown(() => tearDownTestDatabase());

  test('fills empty columns, keeps the diver\'s, and applies', () async {
    await dive('d1', weather: const DivesCompanion(windSpeed: Value(4.0)));

    final out = await tool.call({
      'label': 'Weather',
      'dive_ids': ['d1'],
    }, ctx());

    expectWireResult(out);
    expect(out['applicable'], isTrue);
    expect(fetchOf(out)['updated'], ['d1']);
    final fields =
        ((out['items']! as List).single as Map)['fields']
            as Map<String, Object?>;
    expect(fields.keys, isNot(contains('wind_speed_m_s')));
    expect(fields['weather_source'], {'old': null, 'new': 'openMeteo'});

    final result = await apply(out);
    final saved = await row('d1');
    expect(saved.windSpeed, 4.0);
    expect(saved.humidity, 70.0);
    expect(saved.airTemp, 27.0);
    expect(saved.weatherCode, 0);
    expect(saved.surfacePressure, closeTo(1.013, 1e-9));
    expect(saved.weatherSource, 'openMeteo');
    expect(saved.weatherFetchedAt, fetchedAt.millisecondsSinceEpoch ~/ 1000);

    await revert(result);
    final reverted = await row('d1');
    expect(reverted.windSpeed, 4.0);
    expect(reverted.humidity, isNull);
    expect(reverted.weatherSource, isNull);
    expect(reverted.weatherFetchedAt, isNull);
  });

  test('a fill leaves the source of hand-entered weather alone', () async {
    await dive(
      'd1',
      weather: const DivesCompanion(
        windSpeed: Value(4.0),
        weatherSource: Value('manual'),
      ),
    );

    final out = await tool.call({
      'label': 'Weather',
      'dive_ids': ['d1'],
    }, ctx());
    await apply(out);

    final saved = await row('d1');
    expect(saved.humidity, 70.0);
    expect(saved.weatherSource, 'manual');
    expect(saved.weatherFetchedAt, isNull);
  });

  test('refetch replaces the fetched weather but only fills air and '
      'pressure', () async {
    await dive('d1', weather: complete);

    final missing = await tool.call({
      'label': 'Weather',
      'dive_ids': ['d1'],
    }, ctx());
    expect(missing['applicable'], isFalse);
    expect(fetchOf(missing)['skipped'], [
      {'id': 'd1', 'reason': 'complete'},
    ]);
    expect(requests, isEmpty);

    final out = await tool.call({
      'label': 'Weather again',
      'dive_ids': ['d1'],
      'refetch': true,
    }, ctx());
    await apply(out);

    final saved = await row('d1');
    expect(saved.humidity, 70.0);
    expect(saved.weatherCode, 0);
    expect(saved.windDirection, isNot('north'));
    expect(saved.airTemp, 19.0);
    expect(saved.surfacePressure, 1.0);
    expect(saved.weatherDescription, 'Grey and wet');
    expect(saved.weatherSource, 'openMeteo');
  });

  test('skips what it cannot fetch for, and says why', () async {
    await site('s2', located: false);
    await dive('planned', planned: true);
    await dive('nowhere', siteId: 's2');
    await dive('theirs', diverId: kDiverB);
    await dive('mine');

    final out = await tool.call({
      'label': 'Weather',
      'dive_ids': ['gone', 'planned', 'nowhere', 'theirs', 'mine'],
      'diver_id': kDiverA,
    }, ctx());

    final fetch = fetchOf(out);
    expect(fetch['updated'], ['mine']);
    expect(fetch['skipped'], [
      {'id': 'gone', 'reason': 'not_found'},
      {'id': 'planned', 'reason': 'planned'},
      {'id': 'theirs', 'reason': 'other_diver'},
      {'id': 'nowhere', 'reason': 'no_location'},
    ]);
    expect(out['applicable'], isTrue);
  });

  test('asks the archive once for dives at one place on one day', () async {
    await dive('d1');
    await dive('d2');

    final out = await tool.call({
      'label': 'Weather',
      'dive_ids': ['d1', 'd2', 'd1'],
    }, ctx());

    expect(fetchOf(out)['updated'], ['d1', 'd2']);
    expect(requests, hasLength(1));
  });

  test('a day the archive has nothing for is unavailable', () async {
    await dive('d1');
    respond = () => http.Response('busy', 500);

    final out = await tool.call({
      'label': 'Weather',
      'dive_ids': ['d1'],
    }, ctx());

    expect(out['applicable'], isFalse);
    expect(out.containsKey('plan_id'), isFalse);
    expect(fetchOf(out)['unavailable'], ['d1']);
    expect((await row('d1')).humidity, isNull);
  });

  test('refuses more dives than one call fetches for', () async {
    await expectLater(
      tool.call({
        'label': 'Weather',
        'dive_ids': [for (var i = 0; i <= kMaxConditionsFetchDives; i++) '$i'],
      }, ctx()),
      throwsA(
        isA<AgentToolException>().having(
          (e) => e.code,
          'code',
          AgentToolErrorCode.invalidArgument,
        ),
      ),
    );
  });
}
