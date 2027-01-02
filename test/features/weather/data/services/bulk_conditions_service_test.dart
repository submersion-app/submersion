import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/change_log/data/services/change_log_operation_undo.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/weather/data/services/bulk_conditions_service.dart';
import 'package:submersion/features/weather/data/services/weather_service.dart';

import '../../../../helpers/derived_refresh_recorder.dart';
import '../../../../helpers/test_database.dart';

/// A canned Open-Meteo archive payload. Every hour of the day carries the same
/// values, so a test never has to care which hour the mapper picks.
String _payload({double temp = 27.0, double windKmh = 18.0}) {
  final times = [
    for (var h = 0; h < 24; h++)
      '2024-06-15T${h.toString().padLeft(2, '0')}:00',
  ];
  return jsonEncode({
    'hourly': {
      'time': times,
      'temperature_2m': [for (var _ in times) temp],
      'relative_humidity_2m': [for (var _ in times) 70.0],
      'precipitation': [for (var _ in times) 0.0],
      'cloud_cover': [for (var _ in times) 10.0],
      'wind_speed_10m': [for (var _ in times) windKmh],
      'wind_direction_10m': [for (var _ in times) 90.0],
      'surface_pressure': [for (var _ in times) 1013.0],
      'weathercode': [for (var _ in times) 0],
    },
  });
}

/// A payload whose temperature is the hour number, so an assertion on the
/// filled air temperature says which hour the mapper picked.
String _payloadTempPerHour() {
  final times = [
    for (var h = 0; h < 24; h++)
      '2024-06-15T${h.toString().padLeft(2, '0')}:00',
  ];
  return jsonEncode({
    'hourly': {
      'time': times,
      'temperature_2m': [for (var h = 0; h < 24; h++) h.toDouble()],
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

/// Lets another writer try while the weather of a dive is being written.
class _InterruptedRepository implements DiveRepository {
  _InterruptedRepository(this._dives, this.interrupt);

  final DiveRepository _dives;
  final Future<void> Function() interrupt;

  /// The other writer's save, which may have to wait for this one.
  late Future<void> saved;

  @override
  Future<List<ConditionsCandidate>> getDivesNeedingConditions({
    String? diverId,
    Set<String>? diveIds,
  }) => _dives.getDivesNeedingConditions(diverId: diverId, diveIds: diveIds);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<bool> fillDiveConditions(
    String diveId, {
    WeatherFetchedFor? fetchedFor,
    ConditionsPlace? place,
    double? windSpeed,
    CurrentDirection? windDirection,
    CloudCover? cloudCover,
    Precipitation? precipitation,
    double? humidity,
    int? weatherCode,
    double? airTemp,
    double? surfacePressure,
    required WeatherSource source,
    required DateTime fetchedAt,
  }) async {
    // In no transaction or change-log scope of the run's.
    saved = Zone.root.run(interrupt);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return _dives.fillDiveConditions(
      diveId,
      fetchedFor: fetchedFor,
      place: place,
      windSpeed: windSpeed,
      windDirection: windDirection,
      cloudCover: cloudCover,
      precipitation: precipitation,
      humidity: humidity,
      weatherCode: weatherCode,
      airTemp: airTemp,
      surfacePressure: surfacePressure,
      source: source,
      fetchedAt: fetchedAt,
    );
  }
}

void main() {
  late AppDatabase db;
  late DiveRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<void> insertSite(String id, double lat, double lon) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diveSites)
        .insert(
          DiveSitesCompanion.insert(
            id: id,
            name: 'Site $id',
            createdAt: now,
            updatedAt: now,
            latitude: Value(lat),
            longitude: Value(lon),
          ),
        );
  }

  Future<void> insertDive(
    String id, {
    required String siteId,
    required DateTime at,
    DivesCompanion weather = const DivesCompanion(),
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: id,
            diveDateTime: at.millisecondsSinceEpoch,
            createdAt: now,
            updatedAt: now,
            siteId: Value(siteId),
            windSpeed: weather.windSpeed,
            humidity: weather.humidity,
            airTemp: weather.airTemp,
          ),
        );
  }

  /// A dive whose only empty fillable column is airTemp.
  Future<void> insertDiveMissingOnlyAirTemp(
    String id, {
    required String siteId,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: id,
            diveDateTime: DateTime.utc(2024, 6, 15, 10).millisecondsSinceEpoch,
            createdAt: now,
            updatedAt: now,
            siteId: Value(siteId),
            windSpeed: const Value(4.0),
            windDirection: const Value('north'),
            cloudCover: const Value('clear'),
            precipitation: const Value('none'),
            humidity: const Value(70.0),
            weatherCode: const Value(0),
            surfacePressure: const Value(1.013),
          ),
        );
  }

  /// Builds a service whose HTTP layer records every URL it is asked for.
  ({BulkConditionsService service, List<Uri> requests}) buildService({
    http.Response Function(http.Request request)? respond,
  }) {
    final requests = <Uri>[];
    final client = MockClient((request) async {
      requests.add(request.url);
      return respond?.call(request) ?? http.Response(_payload(), 200);
    });
    return (
      service: BulkConditionsService(
        diveRepository: repository,
        weatherService: WeatherService(client: client),
        requestDelay: Duration.zero,
      ),
      requests: requests,
    );
  }

  Future<Dive> readRow(String id) async =>
      (db.select(db.dives)..where((t) => t.id.equals(id))).getSingle();

  group('BulkConditionsService.countCandidates', () {
    test('counts only dives that can be filled', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertSite('s2', 0, 0);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));
      await insertDive('d2', siteId: 's2', at: DateTime.utc(2024, 6, 15, 10));

      final (:service, :requests) = buildService();

      expect(await service.countCandidates(), 2);
      expect(requests, isEmpty, reason: 'counting must not hit the network');
    });

    test('counts only the chosen dives when given a selection', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));
      await insertDive('d2', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));

      final (:service, :requests) = buildService();

      expect(await service.countCandidates(diveIds: {'d2'}), 1);
    });
  });

  group('BulkConditionsService.countWithoutLocation', () {
    test('counts chosen dives with a gap and nowhere to fetch for', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));
      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: 'siteless',
              diveDateTime: now,
              createdAt: now,
              updatedAt: now,
            ),
          );

      final (:service, :requests) = buildService();

      expect(
        await service.countWithoutLocation(diveIds: {'d1', 'siteless'}),
        1,
      );
      expect(requests, isEmpty, reason: 'counting must not hit the network');
    });
  });

  group('BulkConditionsService.watchCandidateCount', () {
    // The import summary's row (#5336) follows this count, so a dive that
    // gains a location while the summary is open must be picked up.
    test('re-counts when a dive gains a location', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: 'siteless',
              diveDateTime: now,
              createdAt: now,
              updatedAt: now,
            ),
          );
      final (:service, :requests) = buildService();

      final counts = service.watchCandidateCount(diveIds: {'siteless'});
      final expectation = expectLater(counts, emitsInOrder([0, 1]));
      await pumpEventQueue();
      await (db.update(db.dives)..where((t) => t.id.equals('siteless'))).write(
        const DivesCompanion(
          entryLatitude: Value(12.5),
          entryLongitude: Value(-68.25),
        ),
      );

      await expectation;
      expect(requests, isEmpty, reason: 'counting must not hit the network');
    });
  });

  group('BulkConditionsService.watchCandidateCount bursts and failures', () {
    Future<void> touch(String id, double temp) =>
        (db.update(db.dives)..where((t) => t.id.equals(id))).write(
          DivesCompanion(airTemp: Value(temp)),
        );

    // A fetch writes one dive at a time, so an import's run would otherwise
    // queue one count per dive while it writes (#5336).
    test('counts a burst of writes once', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));
      final service = _CountingService(repository);

      final counts = <int>[];
      final sub = service
          .watchCandidateCount(diveIds: {'d1'})
          .listen(counts.add);
      addTearDown(sub.cancel);
      await pumpEventQueue();
      for (var i = 0; i < 5; i++) {
        await touch('d1', 20.0 + i);
      }
      await Future<void>.delayed(_settle * 1.5);

      expect(service.calls, 2, reason: 'one at listen, one for the burst');
      expect(counts, [1, 1]);
      // Letting go must not wait for another write: an `async*` loop parked
      // in `await for` would hang here until one came.
      await sub.cancel().timeout(const Duration(seconds: 2));
    });

    test(
      'a failed count is reported and the next write counts again',
      () async {
        await insertSite('s1', 12.5, -68.25);
        await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));
        final service = _CountingService(repository, failOnCall: 2);

        final events = <Object>[];
        final sub = service
            .watchCandidateCount(diveIds: {'d1'})
            .listen(events.add, onError: (Object e) => events.add('error'));
        addTearDown(sub.cancel);
        await pumpEventQueue();
        await touch('d1', 20);
        await Future<void>.delayed(_settle * 1.5);
        await touch('d1', 21);
        await Future<void>.delayed(_settle * 1.5);

        expect(events, [1, 'error', 1]);
      },
    );
  });

  group('BulkConditionsService.run', () {
    test('touches only the chosen dives when given a selection', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));
      await insertDive('d2', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));

      final (:service, :requests) = buildService();
      final result = await service.run(diveIds: {'d1'});

      expect(result.total, 1);
      expect(result.filled, 1);
      expect((await readRow('d1')).airTemp, 27.0);
      expect((await readRow('d2')).airTemp, isNull);
    });

    test('fetches a siteless dive at its own GPS fix', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: 'gps',
              diveDateTime: DateTime.utc(
                2024,
                6,
                15,
                10,
              ).millisecondsSinceEpoch,
              createdAt: now,
              updatedAt: now,
              entryLatitude: const Value(21.1),
              entryLongitude: const Value(-86.7),
            ),
          );

      final (:service, :requests) = buildService();
      final result = await service.run(diveIds: {'gps'});

      expect(result.filled, 1);
      expect(requests.single.queryParameters['latitude'], '21.1');
      expect(requests.single.queryParameters['longitude'], '-86.7');
    });

    /// Imports the dive "gps" and returns the import's operation.
    Future<String> importDive() => ChangeLogScope.run(
      db,
      source: ChangeLogSource.import,
      body: () async {
        final now = DateTime.now().millisecondsSinceEpoch;
        await db
            .into(db.dives)
            .insert(
              DivesCompanion.insert(
                id: 'gps',
                diveDateTime: DateTime.utc(
                  2024,
                  6,
                  15,
                  10,
                ).millisecondsSinceEpoch,
                createdAt: now,
                updatedAt: now,
                entryLatitude: const Value(21.1),
                entryLongitude: const Value(-86.7),
              ),
            );
        return ChangeLogScope.currentOperationId!;
      },
    );

    test('weather filed under an import goes with the import when it is '
        'undone', () async {
      final operationId = await importDive();

      final result = await buildService().service.run(
        diveIds: {'gps'},
        operationId: operationId,
      );
      expect(result.filled, 1);

      // "Only unchanged records", as the diver can choose.
      final whole = await undoChangeLogOperation(
        operationId,
        includeChangedSince: false,
      );
      expect(whole, isTrue);
      expect(await db.select(db.dives).get(), isEmpty);
    });

    test('an import is undone for good when weather came in while the diver '
        'was asked', () async {
      final operationId = await importDive();
      final changeLog = ChangeLogRepository();
      await changeLog.settleAll();
      final revert = ChangeLogRevertService();
      final plan = await revert.planOperation(operationId);

      await buildService().service.run(
        diveIds: {'gps'},
        operationId: operationId,
      );
      await revert.execute(plan);

      expect(await db.select(db.dives).get(), isEmpty);
      final entry = await (db.select(
        db.changeLogOperations,
      )..where((o) => o.id.equals(operationId))).getSingle();
      expect(entry.revertedById, isNotNull);
    });

    /// Adds a dive "edited" to the import [operationId] made, and changes it
    /// afterwards as the diver would.
    Future<void> addEditedDive(String operationId) async {
      await ChangeLogScope.run(
        db,
        source: ChangeLogSource.import,
        reopenId: operationId,
        body: () async {
          final now = DateTime.now().millisecondsSinceEpoch;
          await db
              .into(db.dives)
              .insert(
                DivesCompanion.insert(
                  id: 'edited',
                  diveDateTime: now,
                  createdAt: now,
                  updatedAt: now,
                ),
              );
        },
      );
      await ChangeLogScope.run(
        db,
        source: ChangeLogSource.manual,
        body: () => (db.update(db.dives)..where((t) => t.id.equals('edited')))
            .write(const DivesCompanion(notes: Value('Mine'))),
      );
    }

    test('undoing only the unchanged dives takes one whose weather came in '
        'while the diver was asked', () async {
      final operationId = await importDive();
      await addEditedDive(operationId);
      await ChangeLogRepository().settleAll();
      final revert = ChangeLogRevertService();
      final plan = await revert.planOperation(operationId);

      final result = await buildService().service.run(
        diveIds: {'gps'},
        operationId: operationId,
      );
      expect(result.filled, 1);
      await revert.execute(plan, includeChangedSince: false);

      final left = await db.select(db.dives).get();
      expect(left.map((d) => d.id), ['edited']);
    });

    test('anything else filed under the import meanwhile still keeps the '
        'dive', () async {
      final operationId = await importDive();
      await ChangeLogRepository().settleAll();
      final revert = ChangeLogRevertService();
      final plan = await revert.planOperation(operationId);

      await ChangeLogScope.run(
        db,
        source: ChangeLogSource.automatic,
        reopenId: operationId,
        body: () =>
            (db.update(db.dives)..where((t) => t.id.equals('gps'))).write(
              const DivesCompanion(windSpeed: Value(3), notes: Value('New')),
            ),
      );
      await revert.execute(plan, includeChangedSince: false);

      expect(await db.select(db.dives).get(), hasLength(1));
    });

    test('a save made while the weather is written is not filed under the '
        'import', () async {
      final operationId = await importDive();
      await insertSite('own', 46.5, 7.5);
      final interrupted = _InterruptedRepository(
        repository,
        () => (db.update(db.diveSites)..where((t) => t.id.equals('own'))).write(
          const DiveSitesCompanion(name: Value('Renamed')),
        ),
      );

      final result = await BulkConditionsService(
        diveRepository: interrupted,
        requestDelay: Duration.zero,
        weatherService: WeatherService(
          client: MockClient((_) async => http.Response(_payload(), 200)),
        ),
      ).run(diveIds: {'gps'}, operationId: operationId);
      await interrupted.saved;

      expect(result.filled, 1);
      final events = await (db.select(
        db.changeLogEvents,
      )..where((e) => e.recordId.equals('own'))).get();
      expect(events, isNotEmpty);
      expect(
        events.map((e) => e.operationId),
        everyElement(isNot(operationId)),
      );
    });

    test('fills conditions for every candidate dive', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));

      final (:service, :requests) = buildService();
      final result = await service.run();

      expect(result.filled, 1);
      final row = await readRow('d1');
      expect(row.humidity, 70.0);
      expect(row.airTemp, 27.0);
      expect(row.weatherCode, 0);
    });

    test('samples the hour the diver entered the water', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 9));

      final (:service, :requests) = buildService(
        respond: (_) => http.Response(_payloadTempPerHour(), 200),
      );
      await service.run();

      // The payload's temperature is the hour number, so 9.0 means the 09:00
      // sample was chosen rather than one shifted by the machine's UTC offset.
      expect((await readRow('d1')).airTemp, 9.0);
    });

    test('paces the requests it makes when a delay is configured', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 9));
      await insertDive('d2', siteId: 's1', at: DateTime.utc(2024, 6, 16, 9));

      final requests = <Uri>[];
      final client = MockClient((request) async {
        requests.add(request.url);
        return http.Response(_payload(), 200);
      });
      final service = BulkConditionsService(
        diveRepository: repository,
        weatherService: WeatherService(client: client),
        requestDelay: const Duration(milliseconds: 1),
      );

      final result = await service.run();

      expect(requests, hasLength(2));
      expect(result.filled, 2);
    });

    test('does not sit through the pacing delay once cancelled', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 9));
      await insertDive('d2', siteId: 's1', at: DateTime.utc(2024, 6, 16, 9));

      // Cancel arrives while the first request is in flight, which is what a
      // diver tapping the button actually does.
      var cancelled = false;
      final requests = <Uri>[];
      final client = MockClient((request) async {
        requests.add(request.url);
        cancelled = true;
        return http.Response(_payload(), 200);
      });
      final service = BulkConditionsService(
        diveRepository: repository,
        weatherService: WeatherService(client: client),
        // Long enough that waiting it out hangs the test rather than passing
        // slowly: the pacing exists to space out the NEXT request, and a
        // cancelled run has no next request to space out.
        requestDelay: const Duration(minutes: 5),
      );

      final result = await service.run(isCancelled: () => cancelled);

      expect(result.cancelled, isTrue);
      expect(result.filled, 1);
      expect(requests, hasLength(1));
    });

    test('fetchEach cancels a request past its timeout, hands none of its '
        'dives on, and moves on', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 9));
      await insertDive('d3', siteId: 's1', at: DateTime.utc(2024, 6, 15, 14));
      await insertDive('d2', siteId: 's1', at: DateTime.utc(2024, 6, 16, 9));

      // The first day's request never answers, as on a stalled connection,
      // until the fetch cancels it.
      final requests = <Uri>[];
      var aborted = false;
      final client = MockClient.streaming((request, _) async {
        requests.add(request.url);
        if (request.url.query.contains('2024-06-15')) {
          await (request as http.Abortable).abortTrigger;
          aborted = true;
          throw http.RequestAbortedException(request.url);
        }
        return http.StreamedResponse(
          Stream.value(utf8.encode(_payload())),
          200,
        );
      });
      final service = BulkConditionsService(
        diveRepository: repository,
        weatherService: WeatherService(client: client),
        requestDelay: Duration.zero,
      );

      final handed = <String, bool>{};
      final cancelled = await service.fetchEach(
        await service.candidates(),
        requestTimeout: const Duration(milliseconds: 20),
        onEach: (candidate, weather) async =>
            handed[candidate.id] = weather != null,
      );

      expect(cancelled, isFalse);
      // A stall is not the archive having nothing: neither dive of the
      // stalled day is handed on, and that day is asked only once.
      expect(handed, {'d2': true});
      expect(requests, hasLength(2));
      // The stalled request was cancelled, not left in flight. The run does
      // not wait for the cancelled request to unwind, so let it.
      await pumpEventQueue();
      expect(aborted, isTrue);
    });

    test('processed counts every bucket the run filled out', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 9));
      await insertSite('s2', 36.7, -4.4);
      await insertDive('d2', siteId: 's2', at: DateTime.utc(2024, 6, 15, 9));

      final (:service, :requests) = buildService(
        respond: (request) => request.url.queryParameters['latitude'] == '12.5'
            ? http.Response('{}', 500)
            : http.Response(_payload(), 200),
      );
      final result = await service.run();

      expect(result.filled, 1);
      expect(result.unavailable, 1);
      expect(result.processed, 2);
    });

    test('a connection that went dead does not hold the run', () async {
      await insertSite('s1', 20.5, -87.4);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));

      final result = await BulkConditionsService(
        diveRepository: repository,
        requestDelay: Duration.zero,
        requestTimeout: const Duration(milliseconds: 20),
        weatherService: WeatherService(
          client: MockClient((_) => Completer<http.Response>().future),
        ),
      ).run();

      expect((result.unavailable, result.processed), (1, 1));
      expect(result.cancelled, isFalse);
    }, timeout: const Timeout(Duration(seconds: 10)));

    test('leaves a dive alone that moved while its weather was '
        'fetched', () async {
      await insertSite('s1', 20.5, -87.4);
      await insertSite('s2', 46.5, 7.5);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));

      final result = await BulkConditionsService(
        diveRepository: repository,
        requestDelay: Duration.zero,
        weatherService: WeatherService(
          client: MockClient((request) async {
            await (db.update(db.dives)..where((t) => t.id.equals('d1'))).write(
              const DivesCompanion(siteId: Value('s2')),
            );
            return http.Response(_payload(), 200);
          }),
        ),
      ).run();

      expect(result.filled, 0);
      final dive = await (db.select(
        db.dives,
      )..where((t) => t.id.equals('d1'))).getSingle();
      expect(dive.windSpeed, isNull);
    });

    test('leaves a dive alone whose entry time changed while its weather was '
        'fetched', () async {
      await insertSite('s1', 20.5, -87.4);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));

      final result = await BulkConditionsService(
        diveRepository: repository,
        requestDelay: Duration.zero,
        weatherService: WeatherService(
          client: MockClient((request) async {
            await (db.update(db.dives)..where((t) => t.id.equals('d1'))).write(
              DivesCompanion(
                diveDateTime: Value(
                  DateTime.utc(2024, 6, 15, 14).millisecondsSinceEpoch,
                ),
              ),
            );
            return http.Response(_payload(), 200);
          }),
        ),
      ).run();

      expect((result.filled, result.unchanged), (0, 1));
    });

    test('leaves a dive alone whose site got other coordinates while its '
        'weather was fetched', () async {
      await insertSite('s1', 20.5, -87.4);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));

      final result = await BulkConditionsService(
        diveRepository: repository,
        requestDelay: Duration.zero,
        weatherService: WeatherService(
          client: MockClient((request) async {
            await (db.update(db.diveSites)..where((t) => t.id.equals('s1')))
                .write(const DiveSitesCompanion(latitude: Value(21.5)));
            return http.Response(_payload(), 200);
          }),
        ),
      ).run();

      expect((result.filled, result.unchanged), (0, 1));
    });

    test('gives up after two requests in a row stalled', () async {
      await insertSite('s1', 20.5, -87.4);
      for (var day = 1; day <= 5; day++) {
        await insertDive(
          'd$day',
          siteId: 's1',
          at: DateTime.utc(2024, 6, day, 10),
        );
      }
      var requests = 0;

      final result = await BulkConditionsService(
        diveRepository: repository,
        requestDelay: Duration.zero,
        weatherService: WeatherService(
          client: MockClient.streaming((request, _) async {
            requests++;
            await (request as http.Abortable).abortTrigger;
            throw http.RequestAbortedException(request.url);
          }),
        ),
      ).run(requestTimeout: const Duration(milliseconds: 20));

      expect(result.cancelled, isTrue);
      expect(requests, 2);
    });

    /// Five dives on five days, each needing a request of its own.
    Future<void> insertFiveDays() async {
      await insertSite('s1', 20.5, -87.4);
      for (var day = 1; day <= 5; day++) {
        await insertDive(
          'd$day',
          siteId: 's1',
          at: DateTime.utc(2024, 6, day, 10),
        );
      }
    }

    test(
      'an unwatched run gives up after two requests in a row failed',
      () async {
        await insertFiveDays();
        for (final respond in <http.Response Function(http.Request)>[
          (_) => throw http.ClientException('no connection'),
          (_) => http.Response('', 429),
        ]) {
          final (:service, :requests) = buildService(respond: respond);

          final result = await service.run(
            requestTimeout: const Duration(seconds: 5),
          );

          expect(requests, hasLength(2));
          expect(result.cancelled, isTrue);
          // Not "the archive has nothing": they are worth asking for again.
          expect(result.unavailable, 0);
        }
      },
    );

    test('an unwatched run goes on past days the archive refuses, and past '
        'one failure', () async {
      await insertFiveDays();
      // Newest first: the 5th fails, the 4th is refused, the 3rd fails.
      final (:service, :requests) = buildService(
        respond: (request) =>
            switch (request.url.queryParameters['start_date']) {
              '2024-06-05' || '2024-06-03' => http.Response('', 503),
              '2024-06-04' => http.Response('{}', 400),
              _ => http.Response(_payload(), 200),
            },
      );

      final result = await service.run(
        requestTimeout: const Duration(seconds: 5),
      );

      expect(requests, hasLength(5));
      expect(result.cancelled, isFalse);
      expect((result.filled, result.unavailable), (2, 1));
    });

    test('sends nothing more for dives no longer wanted or deleted', () async {
      await insertFiveDays();
      var on = true;
      final (:service, :requests) = buildService();

      final result = await service.run(
        // Newest first: the 5th is filled, the 4th deleted, the 3rd filled,
        // and the switch goes off after it.
        isWanted: (id) async => on,
        onProgress: (progress) async {
          if (progress.completed == 2) on = false;
        },
        isCancelled: () {
          if (requests.length == 1) {
            unawaited(
              (db.delete(db.dives)..where((t) => t.id.equals('d4'))).go(),
            );
          }
          return false;
        },
      );

      expect(
        [for (final r in requests) r.queryParameters['start_date']],
        ['2024-06-05', '2024-06-03'],
      );
      expect(result.filled, 2);
      expect(result.cancelled, isFalse);
    });

    test('reuses one response for dives sharing a site and a day', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 9));
      await insertDive('d2', siteId: 's1', at: DateTime.utc(2024, 6, 15, 11));
      await insertDive('d3', siteId: 's1', at: DateTime.utc(2024, 6, 15, 14));

      final (:service, :requests) = buildService();
      final result = await service.run();

      expect(result.filled, 3);
      expect(requests, hasLength(1));
    });

    test('maps each dive sharing a cached day at its own hour', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 9));
      await insertDive('d2', siteId: 's1', at: DateTime.utc(2024, 6, 15, 14));

      final (:service, :requests) = buildService(
        respond: (_) => http.Response(_payloadTempPerHour(), 200),
      );
      await service.run();

      // One request serves both dives, but each reads its own entry hour
      // from it rather than the first dive's mapped result.
      expect(requests, hasLength(1));
      expect((await readRow('d1')).airTemp, 9.0);
      expect((await readRow('d2')).airTemp, 14.0);
    });

    test('fetches separately for the same site on a different day', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 9));
      await insertDive('d2', siteId: 's1', at: DateTime.utc(2024, 6, 16, 9));

      final (:service, :requests) = buildService();
      await service.run();

      expect(requests, hasLength(2));
    });

    test('fetches separately for different sites on the same day', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertSite('s2', 36.7, -4.4);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 9));
      await insertDive('d2', siteId: 's2', at: DateTime.utc(2024, 6, 15, 9));

      final (:service, :requests) = buildService();
      await service.run();

      expect(requests, hasLength(2));
    });

    test('never overwrites a value the diver already entered', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertDive(
        'd1',
        siteId: 's1',
        at: DateTime.utc(2024, 6, 15, 10),
        weather: const DivesCompanion(airTemp: Value(19.0)),
      );

      final (:service, :requests) = buildService();
      await service.run();

      final row = await readRow('d1');
      expect(row.airTemp, 19.0);
      expect(row.humidity, 70.0);
    });

    test(
      'counts a dive as unavailable when the provider has no data',
      () async {
        await insertSite('s1', 12.5, -68.25);
        await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));

        final (:service, :requests) = buildService(
          respond: (_) => http.Response('{}', 500),
        );
        final result = await service.run();

        expect(result.filled, 0);
        expect(result.unavailable, 1);
        final row = await readRow('d1');
        expect(row.humidity, isNull);
      },
    );

    test('a failed day does not abort the remaining dives', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertSite('s2', 36.7, -4.4);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));
      await insertDive('d2', siteId: 's2', at: DateTime.utc(2024, 6, 15, 10));

      final (:service, :requests) = buildService(
        respond: (request) => request.url.queryParameters['latitude'] == '12.5'
            ? http.Response('{}', 500)
            : http.Response(_payload(), 200),
      );
      final result = await service.run();

      expect(result.unavailable, 1);
      expect(result.filled, 1);
      expect((await readRow('d2')).humidity, 70.0);
    });

    test('reports progress for each dive processed', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertDive('d1', siteId: 's1', at: DateTime.utc(2024, 6, 15, 9));
      await insertDive('d2', siteId: 's1', at: DateTime.utc(2024, 6, 16, 9));

      final (:service, :requests) = buildService();
      final seen = <int>[];
      await service.run(onProgress: (p) => seen.add(p.completed));

      expect(seen, [1, 2]);
    });

    test(
      'stops fetching once cancelled and reports the cancellation',
      () async {
        await insertSite('s1', 12.5, -68.25);
        for (var i = 0; i < 5; i++) {
          await insertDive(
            'd$i',
            siteId: 's1',
            at: DateTime.utc(2024, 6, 15 + i, 9),
          );
        }

        final (:service, :requests) = buildService();
        var cancelled = false;
        final result = await service.run(
          onProgress: (p) {
            if (p.completed >= 2) cancelled = true;
          },
          isCancelled: () => cancelled,
        );

        expect(result.cancelled, isTrue);
        expect(result.filled, 2);
        expect(requests, hasLength(2));
      },
    );

    test('counts a dive as unchanged when the one gap has no value', () async {
      await insertSite('s1', 12.5, -68.25);
      // Only airTemp is empty, and the archive has no temperature for this
      // place and day, so the fetch succeeds but fills nothing.
      await insertDiveMissingOnlyAirTemp('d1', siteId: 's1');

      final (:service, :requests) = buildService(
        respond: (_) => http.Response(
          jsonEncode({
            'hourly': {
              'time': ['2024-06-15T10:00'],
              'temperature_2m': [null],
              'relative_humidity_2m': [70.0],
              'precipitation': [0.0],
              'cloud_cover': [10.0],
              'wind_speed_10m': [18.0],
              'wind_direction_10m': [90.0],
              'surface_pressure': [1013.0],
              'weathercode': [0],
            },
          }),
          200,
        ),
      );
      final result = await service.run();

      expect(result.filled, 0);
      expect(result.unchanged, 1);
    });
  });

  group('BulkConditionsService.refetch', () {
    /// A dive with weather, from a fetch unless [source] says otherwise.
    Future<void> insertWithWeather(
      String id, {
      WeatherSource source = WeatherSource.openMeteo,
    }) async {
      await insertDive(
        id,
        siteId: 's1',
        at: DateTime.utc(2024, 6, 15, 10),
        weather: const DivesCompanion(
          windSpeed: Value(1),
          humidity: Value(10),
          airTemp: Value(19),
        ),
      );
      await (db.update(db.dives)..where((t) => t.id.equals(id))).write(
        DivesCompanion(weatherSource: Value(source.name)),
      );
    }

    test('replaces fetched weather, and leaves the diver\'s own', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertWithWeather('fetched');
      await insertWithWeather('own', source: WeatherSource.manual);
      await insertDive('bare', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));
      final (:service, :requests) = buildService();
      const ids = {'fetched', 'own', 'bare'};

      expect(await service.countFetched(ids), 1);
      expect(requests, isEmpty);
      final seen = <int>[];
      final result = await service.refetch(
        diveIds: ids,
        onProgress: (p) => seen.add(p.completed),
      );

      expect((result.filled, result.total), (1, 1));
      expect(seen, [1]);
      final fetched = await readRow('fetched');
      expect((fetched.windSpeed, fetched.humidity), (5.0, 70.0));
      // May be the dive computer's own reading, so it is kept.
      expect(fetched.airTemp, 19);
      expect((await readRow('own')).windSpeed, 1);
      expect((await readRow('bare')).windSpeed, isNull);
    });

    test('replaces fetched weather the diver described, and keeps the '
        'words', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertWithWeather('described', source: WeatherSource.manual);
      final stamp = DateTime.utc(2024, 6, 16).millisecondsSinceEpoch;
      await (db.update(db.dives)..where((t) => t.id.equals('described'))).write(
        DivesCompanion(
          weatherDescription: const Value('Flat calm'),
          weatherFetchedAt: Value(stamp),
        ),
      );
      final (:service, requests: _) = buildService();
      const ids = {'described'};
      expect(await service.countFetched(ids), 1);
      final before = await service.storedConditions(ids);

      expect((await service.refetch(diveIds: ids)).filled, 1);

      final replaced = await readRow('described');
      expect(replaced.windSpeed, 5.0);
      expect(replaced.weatherDescription, 'Flat calm');
      // The read card shows the words only while the source is manual.
      expect(replaced.weatherSource, WeatherSource.manual.name);
      expect(replaced.weatherFetchedAt, isNot(stamp));

      await service.restoreConditions(
        before: before,
        after: await service.storedConditions(ids),
      );
      final restored = await readRow('described');
      expect((restored.windSpeed, restored.weatherFetchedAt), (1, stamp));
    });

    test('filed under the change that moved the dive, it goes back with it '
        'when that is reverted', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertWithWeather('fetched');
      final entry = (await readRow('fetched')).diveDateTime;
      final operationId = await ChangeLogScope.run(
        db,
        source: ChangeLogSource.manual,
        body: () async {
          await (db.update(db.dives)..where((t) => t.id.equals('fetched')))
              .write(DivesCompanion(diveDateTime: Value(entry + 7200000)));
          return ChangeLogScope.currentOperationId!;
        },
      );

      await buildService().service.refetch(
        diveIds: {'fetched'},
        operationId: operationId,
      );
      expect((await readRow('fetched')).windSpeed, 5.0);

      // Nothing counts as changed since: both writes are the operation's.
      final whole = await undoChangeLogOperation(
        operationId,
        includeChangedSince: false,
      );
      expect(whole, isTrue);
      final reverted = await readRow('fetched');
      expect(reverted.diveDateTime, entry);
      expect((reverted.windSpeed, reverted.humidity), (1, 10));
      expect(reverted.surfacePressure, isNull);
    });

    test('keeps the weather when the archive gives none', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertWithWeather('fetched');
      for (final (respond, unavailable, retryIds)
          in <(http.Response Function(http.Request), int, Set<String>)>[
            // Not "the archive has nothing": worth asking again.
            (
              (_) => throw http.ClientException('no connection'),
              0,
              {'fetched'},
            ),
            (
              (_) => http.Response(
                jsonEncode({
                  'hourly': {
                    'time': ['2024-06-15T10:00'],
                    'wind_speed_10m': [null],
                  },
                }),
                200,
              ),
              1,
              {},
            ),
          ]) {
        final (:service, requests: _) = buildService(respond: respond);
        final result = await service.refetch(diveIds: {'fetched'});

        expect((result.filled, result.unavailable), (0, unavailable));
        expect(result.unreached, 1 - unavailable);
        expect(result.retryIds, retryIds);
        expect((await readRow('fetched')).windSpeed, 1);
      }
    });

    test('keeps the weather of a dive whose site moves while it is '
        'fetched', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertWithWeather('fetched');
      final service = BulkConditionsService(
        diveRepository: repository,
        requestDelay: Duration.zero,
        weatherService: WeatherService(
          client: MockClient((_) async {
            await (db.update(db.diveSites)..where((t) => t.id.equals('s1')))
                .write(const DiveSitesCompanion(latitude: Value(40)));
            return http.Response(_payload(), 200);
          }),
        ),
      );

      final result = await service.refetch(diveIds: {'fetched'});

      expect((result.filled, result.changedMeanwhile), (0, 1));
      expect((await readRow('fetched')).windSpeed, 1);
    });

    test('can be taken back, except where the weather was edited '
        'since', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertWithWeather('a');
      await insertWithWeather('edited');
      await insertWithWeather('untouched', source: WeatherSource.manual);
      final (:service, requests: _) = buildService();
      const ids = {'a', 'edited', 'untouched'};

      final before = await service.storedConditions(ids);
      await service.refetch(diveIds: ids);
      final after = await service.storedConditions(ids);
      await (db.update(db.dives)..where((t) => t.id.equals('edited'))).write(
        const DivesCompanion(windSpeed: Value(9)),
      );
      // A pressure the refetch filled goes again too.
      expect((await readRow('a')).surfacePressure, isNotNull);
      await service.restoreConditions(before: before, after: after);

      expect((await service.storedConditions({'a'}))['a'], before['a']);
      expect((await readRow('edited')).windSpeed, 9);
      expect((await readRow('untouched')).windSpeed, 1);
    });

    test('keeps weather the diver edits while it is fetched', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertWithWeather('fetched');
      final service = BulkConditionsService(
        diveRepository: repository,
        requestDelay: Duration.zero,
        weatherService: WeatherService(
          client: MockClient((_) async {
            await (db.update(db.dives)..where((t) => t.id.equals('fetched')))
                .write(const DivesCompanion(windSpeed: Value(7)));
            return http.Response(_payload(), 200);
          }),
        ),
      );

      final result = await service.refetch(diveIds: {'fetched'});

      expect((result.filled, result.changedMeanwhile), (0, 1));
      expect((await readRow('fetched')).windSpeed, 7);
    });

    test('a run, a refetch and a restore have what is worked out from the '
        'dives they wrote built again', () async {
      // Each write re-stamps its dive, and a summary with another stamp is
      // not read.
      await insertSite('s1', 12.5, -68.25);
      await insertWithWeather('fetched');
      await insertWithWeather('own', source: WeatherSource.manual);
      await insertDive('bare', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));
      final (:service, requests: _) = buildService();

      final afterRun = recordDerivedRefreshes();
      await service.run(diveIds: {'bare'});
      expect(afterRun.summaries, [
        {'bare'},
      ]);
      expect(afterRun.metrics, afterRun.summaries);

      const ids = {'fetched', 'own'};
      final before = await service.storedConditions(ids);
      final afterRefetch = recordDerivedRefreshes();
      await service.refetch(diveIds: ids);
      expect(afterRefetch.summaries, [
        {'fetched'},
      ]);
      expect(afterRefetch.metrics, afterRefetch.summaries);

      final after = await service.storedConditions(ids);
      final afterRestore = recordDerivedRefreshes();
      await service.restoreConditions(before: before, after: after);
      expect(afterRestore.summaries.single, contains('fetched'));
      expect(afterRestore.metrics, afterRestore.summaries);
    });

    test('a run that wrote nothing asks for nothing', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertDive('bare', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));
      final refreshes = recordDerivedRefreshes();

      await buildService(
        respond: (_) => http.Response('{}', 400),
      ).service.run(diveIds: {'bare'});

      expect(refreshes.summaries, isEmpty);
      expect(refreshes.metrics, isEmpty);
    });

    test('a run that fails part way still asks for the dives it '
        'wrote', () async {
      await insertSite('s1', 12.5, -68.25);
      await insertDive('a', siteId: 's1', at: DateTime.utc(2024, 6, 15, 12));
      await insertDive('b', siteId: 's1', at: DateTime.utc(2024, 6, 15, 10));
      final refreshes = recordDerivedRefreshes();

      await expectLater(
        buildService().service.run(
          diveIds: {'a', 'b'},
          onProgress: (p) => throw StateError('stopped'),
        ),
        throwsStateError,
      );

      expect(refreshes.summaries, [
        {'a'},
      ]);
    });
  });
}

const _settle = Duration(seconds: 1);

/// Counts [countCandidates] calls, and throws on call [failOnCall] when set.
class _CountingService extends BulkConditionsService {
  _CountingService(DiveRepository repository, {this.failOnCall})
    : super(
        diveRepository: repository,
        // Far longer than a test's writes take, even on a loaded runner, so a
        // burst always settles as one.
        countSettleDelay: _settle,
        weatherService: WeatherService(
          client: MockClient((_) async => http.Response('{}', 500)),
        ),
      );

  final int? failOnCall;
  int calls = 0;

  @override
  Future<int> countCandidates({String? diverId, Set<String>? diveIds}) {
    calls++;
    if (calls == failOnCall) throw StateError('database is locked');
    return super.countCandidates(diverId: diverId, diveIds: diveIds);
  }
}
