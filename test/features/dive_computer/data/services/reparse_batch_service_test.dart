import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_batch_service.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/test_database.dart';

/// Fails to read the sources of the dive named [broken].
class _UnreadableDive extends ReparseService {
  _UnreadableDive({required super.db, required this.broken});

  final String broken;

  @override
  Future<List<DiveDataSourcesData>> getSourcesForDiveReparse(String diveId) {
    if (diveId == broken) throw StateError('corrupt raw data');
    return super.getSourcesForDiveReparse(diveId);
  }
}

/// Throws from the write of source [failingSource], after any earlier
/// source of the same dive has been written.
class _WriteFault extends ReparseService {
  _WriteFault({required super.db, required this.failingSource});

  final String failingSource;

  @override
  Future<({bool profilePreserved, List<HandSetReviewChange> handSetKept})>
  applyParsedUpdate({
    required String diveId,
    required String sourceRowId,
    required pigeon.ParsedDive parsed,
    required String? descriptorVendor,
    required String? descriptorProduct,
    required int? descriptorModel,
    required String? libdivecomputerVersion,
    Uint8List? rawData,
    Uint8List? rawFingerprint,
    bool registerTransmitters = true,
    Iterable<HandSetReviewChange> replaceHandSet = const [],
  }) {
    if (sourceRowId == failingSource) throw StateError('disk full');
    return super.applyParsedUpdate(
      diveId: diveId,
      sourceRowId: sourceRowId,
      parsed: parsed,
      descriptorVendor: descriptorVendor,
      descriptorProduct: descriptorProduct,
      descriptorModel: descriptorModel,
      libdivecomputerVersion: libdivecomputerVersion,
      rawData: rawData,
      rawFingerprint: rawFingerprint,
      registerTransmitters: registerTransmitters,
      replaceHandSet: replaceHandSet,
    );
  }
}

/// Reports every write as one that left a combined dive's profile alone.
class _CombinedDives extends ReparseService {
  _CombinedDives({required super.db});

  @override
  Future<({bool profilePreserved, List<HandSetReviewChange> handSetKept})>
  applyParsedUpdate({
    required String diveId,
    required String sourceRowId,
    required pigeon.ParsedDive parsed,
    required String? descriptorVendor,
    required String? descriptorProduct,
    required int? descriptorModel,
    required String? libdivecomputerVersion,
    Uint8List? rawData,
    Uint8List? rawFingerprint,
    bool registerTransmitters = true,
    Iterable<HandSetReviewChange> replaceHandSet = const [],
  }) async => (profilePreserved: true, handSetKept: const <HandSetChange>[]);
}

void main() {
  late AppDatabase db;
  late ReparseBatchService batch;

  setUp(() async {
    db = createTestDatabase();
    batch = ReparseBatchService(ReparseService(db: db));
    await insertDiver(db, 'diver-1');
    await insertDiver(db, 'diver-2');
  });

  tearDown(() => db.close());

  final now = DateTime.utc(2026, 1, 15, 10);

  Future<void> addComputer(String id, {String? name}) => db
      .into(db.diveComputers)
      .insert(
        DiveComputersCompanion(
          id: Value(id),
          name: Value(name ?? 'Computer $id'),
          createdAt: Value(now.millisecondsSinceEpoch),
          updatedAt: Value(now.millisecondsSinceEpoch),
        ),
      );

  Future<void> addDive(String id, {String diverId = 'diver-1'}) =>
      insertDive(db, id, diverId: diverId);

  Future<void> addSource({
    required String id,
    required String diveId,
    String? computerId,
    bool withRawData = true,
    String? vendor = 'Shearwater',
    String? product = 'Perdix',
    int? model = 42,
    double? snapshotWaterTemp,
  }) => db
      .into(db.diveDataSources)
      .insert(
        DiveDataSourcesCompanion(
          id: Value(id),
          diveId: Value(diveId),
          computerId: Value(computerId),
          isPrimary: const Value(true),
          sourceFormat: const Value('dive_computer'),
          rawData: Value(withRawData ? Uint8List.fromList([1, 2, 3]) : null),
          descriptorVendor: Value(vendor),
          descriptorProduct: Value(product),
          descriptorModel: Value(model),
          waterTemp: Value(snapshotWaterTemp),
          importedAt: Value(now),
          createdAt: Value(now),
        ),
      );

  Future<DateTime?> lastParsedAt(String sourceId) async {
    final row = await (db.select(
      db.diveDataSources,
    )..where((t) => t.id.equals(sourceId))).getSingle();
    return row.lastParsedAt;
  }

  pigeon.ParsedDive parsedDive({
    List<pigeon.TankInfo> tanks = const [],
    List<pigeon.GasMix> gasMixes = const [],
  }) => pigeon.ParsedDive(
    fingerprint: 'fp',
    dateTimeYear: 2026,
    dateTimeMonth: 1,
    dateTimeDay: 15,
    dateTimeHour: 10,
    dateTimeMinute: 0,
    dateTimeSecond: 0,
    maxDepthMeters: 25,
    avgDepthMeters: 14,
    durationSeconds: 3000,
    minTemperatureCelsius: 18,
    samples: [
      pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0),
      pigeon.ProfileSample(timeSeconds: 60, depthMeters: 10),
      pigeon.ProfileSample(timeSeconds: 120, depthMeters: 25),
      pigeon.ProfileSample(timeSeconds: 180, depthMeters: 5),
    ],
    tanks: tanks,
    gasMixes: gasMixes,
    events: [],
  );

  Future<pigeon.ParsedDive> okParse(
    String vendor,
    String product,
    int model,
    Uint8List rawData,
  ) async => parsedDive();

  group('run', () {
    test('re-parses every dive and reports succeeded', () async {
      await addDive('d1');
      await addDive('d2');
      await addSource(id: 's1', diveId: 'd1');
      await addSource(id: 's2', diveId: 'd2');

      final result = await batch.run(['d1', 'd2'], parseFn: okParse);

      expect(result.total, 2);
      expect(result.succeeded, 2);
      expect(result.failed, 0);
      expect(result.notProcessed, 0);
      expect(result.cancelled, isFalse);
      expect(await lastParsedAt('s1'), isNotNull);
      expect(await lastParsedAt('s2'), isNotNull);
    });

    test('skips dives with no raw data', () async {
      await addDive('d1');
      await addSource(id: 's1', diveId: 'd1', withRawData: false);
      await addDive('d2');

      final result = await batch.run(['d1', 'd2'], parseFn: okParse);

      expect(result.skipped, 2);
      expect(result.succeeded, 0);
      expect(result.failed, 0);
    });

    test(
      'applies nothing on a dive when one of its sources fails to parse',
      () async {
        await addDive('d1');
        await addSource(id: 'src-a', diveId: 'd1');
        await addSource(id: 'src-b', diveId: 'd1', vendor: 'Suunto');

        final result = await batch.run(
          ['d1'],
          parseFn: (vendor, product, model, raw) async {
            if (vendor == 'Suunto') throw Exception('bad bytes');
            return parsedDive();
          },
        );

        expect(result.succeeded, 0);
        expect(result.failures.single.diveId, 'd1');
        expect(result.failures.single.error, contains('bad bytes'));
        expect(await lastParsedAt('src-a'), isNull);
        expect(await lastParsedAt('src-b'), isNull);
      },
    );

    test('records the native parser\'s message, not its wrapper', () async {
      await addDive('d1');
      await addSource(id: 's1', diveId: 'd1');

      final result = await batch.run(
        ['d1'],
        parseFn: (vendor, product, model, raw) async => throw PlatformException(
          code: 'PARSE_ERROR',
          message: 'Failed to parse raw dive data: unsupported model',
        ),
      );

      expect(
        result.failures.single.error,
        'Failed to parse raw dive data: unsupported model',
      );
    });

    test('a dive whose sources cannot be read fails alone', () async {
      batch = ReparseBatchService(_UnreadableDive(db: db, broken: 'd1'));
      await addDive('d1');
      await addDive('d2');
      await addSource(id: 's1', diveId: 'd1');
      await addSource(id: 's2', diveId: 'd2');

      final result = await batch.run(['d1', 'd2'], parseFn: okParse);

      expect(result.failures.single.diveId, 'd1');
      expect(result.failures.single.error, contains('corrupt raw data'));
      expect(result.succeeded, 1);
      expect(await lastParsedAt('s2'), isNotNull);
    });

    test(
      'rolls a failed dive back and refreshes only committed dives',
      () async {
        final refreshed = <String>[];
        batch = ReparseBatchService(
          _WriteFault(db: db, failingSource: 's-b2'),
          scheduleRefresh: refreshed.addAll,
        );
        await addDive('ok');
        await addSource(id: 's-ok', diveId: 'ok');
        // Source a1 is written before b2's write fails.
        await addDive('partial');
        await addSource(id: 's-a1', diveId: 'partial');
        await addSource(id: 's-b2', diveId: 'partial');
        // Fails to parse, so nothing of it is written.
        await addDive('untouched');
        await addSource(id: 's-x', diveId: 'untouched', vendor: null);

        var syncNotices = 0;
        final subscription = SyncEventBus.changes.listen((_) => syncNotices++);
        addTearDown(subscription.cancel);
        final result = await batch.run([
          'ok',
          'partial',
          'untouched',
        ], parseFn: okParse);

        expect(result.succeeded, 1);
        expect(result.failed, 2);
        expect(await lastParsedAt('s-a1'), isNull);
        expect(await lastParsedAt('s-b2'), isNull);
        expect(refreshed, ['ok']);
        await Future<void>.delayed(Duration.zero);
        expect(syncNotices, 1);
      },
    );

    test('counts a combined dive that kept its profile as succeeded', () async {
      batch = ReparseBatchService(_CombinedDives(db: db));
      await addDive('d1');
      await addSource(id: 's1', diveId: 'd1');

      final result = await batch.run(['d1'], parseFn: okParse);

      expect(result.succeeded, 1);
      expect(result.profilesPreserved, 1);
    });

    test('counts missing descriptors as a failure', () async {
      await addDive('d1');
      await addSource(
        id: 's1',
        diveId: 'd1',
        vendor: null,
        product: null,
        model: null,
      );

      final result = await batch.run(['d1'], parseFn: okParse);

      expect(result.failures.single.error, missingDescriptorsError);
      expect(await lastParsedAt('s1'), isNull);
    });

    test('counts an empty parse as a failure', () async {
      await addDive('d1');
      await addSource(id: 's1', diveId: 'd1');

      final result = await batch.run(
        ['d1'],
        parseFn: (vendor, product, model, raw) async => pigeon.ParsedDive(
          fingerprint: '',
          dateTimeYear: 0,
          dateTimeMonth: 0,
          dateTimeDay: 0,
          dateTimeHour: 0,
          dateTimeMinute: 0,
          dateTimeSecond: 0,
          maxDepthMeters: 0,
          avgDepthMeters: 0,
          durationSeconds: 0,
          samples: [],
          tanks: [],
          gasMixes: [],
          events: [],
        ),
      );

      expect(result.failed, 1);
      expect(await lastParsedAt('s1'), isNull);
    });

    test('with computerId leaves other computers\' sources alone', () async {
      await addComputer('comp-A');
      await addComputer('comp-B');
      await addDive('d1');
      await addSource(id: 'src-a', diveId: 'd1', computerId: 'comp-A');
      await addSource(id: 'src-b', diveId: 'd1', computerId: 'comp-B');

      final result = await batch.run(
        ['d1'],
        parseFn: okParse,
        computerId: 'comp-A',
      );

      expect(result.succeeded, 1);
      expect(await lastParsedAt('src-a'), isNotNull);
      expect(await lastParsedAt('src-b'), isNull);
    });

    test(
      'stops when cancelled and reports the rest as not processed',
      () async {
        for (final id in ['d1', 'd2', 'd3']) {
          await addDive(id);
          await addSource(id: 's-$id', diveId: id);
        }
        var cancelled = false;

        final result = await batch.run(
          ['d1', 'd2', 'd3'],
          parseFn: okParse,
          onProgress: (done, total) => cancelled = true,
          isCancelled: () => cancelled,
        );

        expect(result.succeeded, 1);
        expect(result.notProcessed, 2);
        expect(result.cancelled, isTrue);
        expect(await lastParsedAt('s-d2'), isNull);
      },
    );

    test('reports progress after every dive', () async {
      await addDive('d1');
      await addSource(id: 's1', diveId: 'd1');
      await addDive('d2');
      await addDive('d3');
      await addSource(id: 's3', diveId: 'd3', vendor: null);
      final calls = <(int, int)>[];

      await batch.run(
        ['d1', 'd2', 'd3'],
        parseFn: okParse,
        onProgress: (done, total) => calls.add((done, total)),
      );

      expect(calls, [(1, 3), (2, 3), (3, 3)]);
    });

    test('records one change-log operation for the whole run', () async {
      await addDive('d1');
      await addDive('d2');
      await addSource(id: 's1', diveId: 'd1');
      await addSource(id: 's2', diveId: 'd2');
      await db.delete(db.changeLogOperations).go();

      await batch.run(['d1', 'd2'], parseFn: okParse);

      final operations = await db.select(db.changeLogOperations).get();
      expect(operations, hasLength(1));
      expect(operations.single.label, ChangeLogLabels.reparse);
    });

    test('a transmitter registration that throws fails no dive and stops '
        'no run', () async {
      await addDive('d1');
      await addDive('d2');
      await addSource(id: 's1', diveId: 'd1');
      await addSource(id: 's2', diveId: 'd2');
      final registered = <String>[];

      final result = await ReparseBatchService(
        ReparseService(db: db),
        scheduleRefresh: (_) {},
        registerTransmitters: (diveIds) async {
          registered.addAll(diveIds);
          throw StateError('database is locked');
        },
      ).run(['d1', 'd2'], parseFn: okParse);

      expect(registered, ['d1', 'd2']);
      expect(result.failures, isEmpty);
      expect(result.succeeded, 2);
      expect(await lastParsedAt('s2'), isNotNull);
    });

    test('files the transmitter a re-parse registers under its operation, '
        'so Undo takes it back too', () async {
      // The registrar works on the app database (#3676); the batch's is this
      // file's, so register it for the test and put the singleton back after.
      DatabaseService.instance.setTestDatabase(db);
      addTearDown(DatabaseService.instance.resetForTesting);
      await addDive('d1');
      await addSource(id: 's1', diveId: 'd1');
      await db.delete(db.changeLogOperations).go();

      await batch.run(
        ['d1'],
        parseFn: (vendor, product, model, rawData) async => parsedDive(
          tanks: [
            pigeon.TankInfo(
              index: 0,
              gasMixIndex: 0,
              startPressureBar: 200,
              endPressureBar: 100,
              transmitterSerial: 333333,
            ),
          ],
          gasMixes: [pigeon.GasMix(index: 0, o2Percent: 21, hePercent: 0)],
        ),
      );

      expect(await db.select(db.transmitters).get(), hasLength(1));
      final operations = await db.select(db.changeLogOperations).get();
      expect(operations, hasLength(1));
      final registered = [
        for (final e in await logEvents(db))
          if (e['table_name'] == 'transmitters' ||
              e['table_name'] == 'equipment')
            e['operation_id'],
      ];
      expect(registered, isNotEmpty);
      expect(registered, everyElement(operations.single.id));
    });
  });

  // Values the diver set by hand (issue #4909): the parse gives 18 degrees.
  group('values set by hand', () {
    Future<void> markWaterTemp(String diveId, double temp) =>
        db.customStatement(
          'UPDATE dives SET water_temp = ?, '
          "hand_set_fields = '[\"waterTemp\"]' WHERE id = ?",
          [temp, diveId],
        );

    Future<double?> waterTemp(String diveId) async => (await (db.select(
      db.dives,
    )..where((t) => t.id.equals(diveId))).getSingle()).waterTemp;

    test('a run keeps them and counts the dives that kept one', () async {
      for (final id in ['d1', 'd2', 'd3']) {
        await addDive(id);
        await addSource(id: 's$id', diveId: id);
      }
      await markWaterTemp('d1', 24);
      // The diver's value is the parse's: nothing kept against it.
      await markWaterTemp('d2', 18);

      final result = await batch.run(['d1', 'd2', 'd3'], parseFn: okParse);

      expect(result.succeeded, 3);
      expect(result.handSetKept, 1);
      expect(await waterTemp('d1'), 24);
      expect(await waterTemp('d3'), 18);
    });

    test('the single-dive preview lists them and writes nothing', () async {
      await addDive('d1');
      await addSource(id: 's1', diveId: 'd1');
      await markWaterTemp('d1', 24);

      final changes = await batch.previewSingleDive('d1', parseFn: okParse);

      expect(
        [
          for (final c in changes.cast<HandSetChange>())
            (c.field, c.storedValue, c.parsedValue),
        ],
        [(HandSetField.waterTemp, 24.0, 18.0)],
      );
      expect(await lastParsedAt('s1'), isNull);
    });

    test('the preview of a dive with nothing marked parses nothing', () async {
      await addDive('d1');
      await addSource(id: 's1', diveId: 'd1');

      var parses = 0;
      final changes = await batch.previewSingleDive(
        'd1',
        parseFn: (vendor, product, model, raw) {
          parses++;
          return okParse(vendor, product, model, raw);
        },
      );

      expect(changes, isEmpty);
      expect(parses, 0);
    });

    test('the preview of a dive that fails to parse is empty', () async {
      await addDive('d1');
      await addSource(id: 's1', diveId: 'd1');
      await markWaterTemp('d1', 24);

      final changes = await batch.previewSingleDive(
        'd1',
        parseFn: (_, _, _, _) async => throw StateError('bad bytes'),
      );

      expect(changes, isEmpty);
    });

    // A value corrected before marks existed carries none; the source
    // snapshot, still the computer's 20 degrees, shows it moved (#5528).
    Future<void> correctUnmarked(String diveId, double temp) async {
      await addDive(diveId);
      await addSource(id: 's$diveId', diveId: diveId, snapshotWaterTemp: 20);
      await db.customStatement('UPDATE dives SET water_temp = ? WHERE id = ?', [
        temp,
        diveId,
      ]);
    }

    test('a run keeps a value corrected before marks existed', () async {
      await correctUnmarked('d1', 24);
      // As the computer recorded it: the parse replaces it.
      await correctUnmarked('d2', 20);

      final result = await batch.run(['d1', 'd2'], parseFn: okParse);

      expect(result.succeeded, 2);
      expect(result.handSetKept, 1);
      expect(await waterTemp('d1'), 24);
      expect(await waterTemp('d2'), 18);
    });

    test('the single-dive preview lists a value corrected before marks '
        'existed', () async {
      await correctUnmarked('d1', 24);

      final changes = await batch.previewSingleDive('d1', parseFn: okParse);

      expect(
        [
          for (final c in changes.cast<HandSetChange>())
            (c.field, c.storedValue, c.parsedValue),
        ],
        [(HandSetField.waterTemp, 24.0, 18.0)],
      );
    });

    test('a single-dive re-parse takes the parse where the diver chose '
        'it', () async {
      await addDive('d1');
      await addSource(id: 's1', diveId: 'd1');
      await markWaterTemp('d1', 24);

      final result = await batch.reparseSingleDive(
        'd1',
        parseFn: okParse,
        replaceHandSet: const [
          HandSetChange(
            field: HandSetField.waterTemp,
            storedValue: 24.0,
            parsedValue: 18.0,
          ),
        ],
      );

      expect(result.errors, isEmpty);
      expect(await waterTemp('d1'), 18);
    });
  });

  group('candidate queries', () {
    test('diveIdsWithRawData filters by diver', () async {
      await addDive('d1');
      await addDive('d2', diverId: 'diver-2');
      await addDive('d3');
      await addSource(id: 's1', diveId: 'd1');
      await addSource(id: 's2', diveId: 'd2');
      await addSource(id: 's3', diveId: 'd3', withRawData: false);

      expect(await batch.diveIdsWithRawData(diverId: 'diver-1'), ['d1']);
      expect((await batch.diveIdsWithRawData(diverId: null)).toSet(), {
        'd1',
        'd2',
      });
    });

    test('diveIdsWithRawData lists a multi-source dive once', () async {
      await addDive('d1');
      await addSource(id: 's1', diveId: 'd1');
      await addSource(id: 's2', diveId: 'd1');

      expect(await batch.diveIdsWithRawData(diverId: 'diver-1'), ['d1']);
    });

    test('diveIdsForComputer returns only that computer\'s dives', () async {
      await addComputer('comp-A');
      await addComputer('comp-B');
      await addDive('d1');
      await addDive('d2');
      await addSource(id: 's1', diveId: 'd1', computerId: 'comp-A');
      await addSource(id: 's2', diveId: 'd2', computerId: 'comp-B');

      expect(await batch.diveIdsForComputer('comp-A'), ['d1']);
    });

    test('withRawData keeps input order and drops dives without', () async {
      await addDive('d1');
      await addDive('d2');
      await addDive('d3');
      await addSource(id: 's1', diveId: 'd1');
      await addSource(id: 's3', diveId: 'd3');

      expect(await batch.withRawData(['d3', 'd2', 'd1']), ['d3', 'd1']);
    });

    test('withRawData reads past one chunk of ids', () async {
      await addDive('d1');
      await addSource(id: 's1', diveId: 'd1');
      final ids = [for (var i = 0; i < 2000; i++) 'none-$i', 'd1'];

      expect(await batch.withRawData(ids), ['d1']);
    });

    test('rawDataCountsByComputer groups by computer', () async {
      await addComputer('comp-A', name: 'Perdix');
      await addComputer('comp-B', name: 'Teric');
      for (final id in ['d1', 'd2', 'd3']) {
        await addDive(id);
      }
      await addSource(id: 's1', diveId: 'd1', computerId: 'comp-A');
      await addSource(id: 's2', diveId: 'd2', computerId: 'comp-A');
      await addSource(id: 's3', diveId: 'd3', computerId: 'comp-B');

      final counts = await batch.rawDataCountsByComputer(diverId: 'diver-1');

      expect(
        {for (final c in counts) c.computerName: c.dives},
        {'Perdix': 2, 'Teric': 1},
      );
    });

    test('diveCountWithoutRawData counts dives with no raw data', () async {
      await addDive('d1');
      await addDive('d2');
      await addDive('d3', diverId: 'diver-2');
      await addSource(id: 's1', diveId: 'd1');

      expect(await batch.diveCountWithoutRawData(diverId: 'diver-1'), 1);
    });
  });
}
