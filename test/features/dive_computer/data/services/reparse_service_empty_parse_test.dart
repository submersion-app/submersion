import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_empty_parse.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';

/// A re-parse that comes back with no samples or no duration must leave the
/// source, the dive and its profile untouched (issue #3368).
void main() {
  late AppDatabase db;
  late ReparseService service;
  late ProfileSeriesRepository profileSeries;

  final nowMs = DateTime.utc(2026, 1, 15, 10, 0).millisecondsSinceEpoch;
  final storedStartMs = DateTime.utc(2025, 6, 1, 9, 30).millisecondsSinceEpoch;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    service = ReparseService(db: db);
    profileSeries = ProfileSeriesRepository(
      database: db,
      syncRepository: SyncRepository(database: db),
    );

    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion(
            id: const Value('comp-1'),
            name: const Value('Mares Genius'),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('dive-1'),
            diveDateTime: Value(storedStartMs),
            entryTime: Value(storedStartMs),
            maxDepth: const Value(31.5),
            avgDepth: const Value(18.2),
            runtime: const Value(2880),
            bottomTime: const Value(2400),
            notes: const Value(''),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    final importedAt = DateTime.fromMillisecondsSinceEpoch(nowMs);
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: const Value('src-1'),
            diveId: const Value('dive-1'),
            computerId: const Value('comp-1'),
            isPrimary: const Value(true),
            sourceFormat: const Value('dive_computer'),
            maxDepth: const Value(31.5),
            duration: const Value(2880),
            descriptorVendor: const Value('Mares'),
            descriptorProduct: const Value('Smart'),
            descriptorModel: const Value(16),
            rawData: Value(Uint8List.fromList([1, 2, 3])),
            importedAt: Value(importedAt),
            createdAt: Value(importedAt),
          ),
        );
    await profileSeries.insertSeries(
      id: 'prof-1',
      diveId: 'dive-1',
      computerId: 'comp-1',
      sourceId: 'src-1',
      isPrimary: true,
      samples: const [
        ProfileSample(timestamp: 0, depth: 0),
        ProfileSample(timestamp: 600, depth: 31.5),
        ProfileSample(timestamp: 2880, depth: 0),
      ],
      now: 1000,
    );
  });

  tearDown(() => db.close());

  pigeon.ParsedDive parsedWith({
    required int durationSeconds,
    required double maxDepthMeters,
    required List<pigeon.ProfileSample> samples,
    double avgDepthMeters = 0,
  }) {
    return pigeon.ParsedDive(
      fingerprint: 'fp',
      dateTimeYear: 0,
      dateTimeMonth: 0,
      dateTimeDay: 0,
      dateTimeHour: 0,
      dateTimeMinute: 0,
      dateTimeSecond: 0,
      maxDepthMeters: maxDepthMeters,
      avgDepthMeters: avgDepthMeters,
      durationSeconds: durationSeconds,
      samples: samples,
      tanks: const [],
      gasMixes: const [],
      events: const [],
    );
  }

  /// The parse the reporter's Mares Genius came back with: nothing at all.
  final emptyParse = parsedWith(
    durationSeconds: 0,
    maxDepthMeters: 0,
    samples: const [],
  );

  Future<void> expectUntouched() async {
    final dive = await (db.select(
      db.dives,
    )..where((t) => t.id.equals('dive-1'))).getSingle();
    expect(dive.maxDepth, 31.5);
    expect(dive.avgDepth, 18.2);
    expect(dive.runtime, 2880);
    expect(dive.bottomTime, 2400);
    expect(dive.diveDateTime, storedStartMs);
    expect(dive.updatedAt, nowMs);

    final source = await (db.select(
      db.diveDataSources,
    )..where((t) => t.id.equals('src-1'))).getSingle();
    expect(source.maxDepth, 31.5);
    expect(source.duration, 2880);
    expect(source.lastParsedAt, isNull);

    final series = await profileSeries.getSeriesForDive('dive-1');
    expect(series.map((s) => s.id), ['prof-1']);
    expect(series.single.isPrimary, isTrue);
    expect(series.single.samples, hasLength(3));

    // Nothing was staged for sync, so a peer is not handed a no-op rewrite.
    final staged = await db.select(db.syncRecords).get();
    expect(
      staged.where(
        (r) => r.entityType == 'dives' || r.entityType == 'diveDataSources',
      ),
      isEmpty,
    );
  }

  Future<pigeon.ParsedDive> Function(String, String, int, Uint8List) returning(
    pigeon.ParsedDive parsed,
  ) =>
      (_, _, _, _) async => parsed;

  test(
    'refuses a partial recording before any source change is committed',
    () async {
      final partial = parsedWith(
        durationSeconds: 2880,
        maxDepthMeters: 31.5,
        samples: [pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0)],
      );
      final result = await service.reparseDive(
        'dive-1',
        parseFn: returning(partial),
      );
      expect(result.errors, isNotEmpty);
      await expectUntouched();
    },
  );

  test('refuses a flat profile over a recording with depth, even when the '
      'source records no maximum depth', () async {
    await db.customStatement('UPDATE dive_data_sources SET max_depth = NULL');
    final flat = parsedWith(
      durationSeconds: 2880,
      maxDepthMeters: 0,
      samples: [
        for (final t in [0, 600, 2880])
          pigeon.ProfileSample(timeSeconds: t, depthMeters: 0),
      ],
    );
    final result = await service.reparseDive(
      'dive-1',
      parseFn: returning(flat),
    );
    expect(result.errors, isNotEmpty);
    final series = await profileSeries.getSeriesForDive('dive-1');
    expect(series.map((s) => s.id), ['prof-1']);
    expect(series.single.summary.maxDepth, 31.5);
    expect((await db.select(db.dives).getSingle()).maxDepth, 31.5);
  });

  test('refuses a flat profile on a dive with no stored recording when the '
      'source records a depth', () async {
    await db.customStatement('DELETE FROM dive_profile_series');
    final flat = parsedWith(
      durationSeconds: 2880,
      maxDepthMeters: 0,
      samples: [
        for (final t in [0, 600, 2880])
          pigeon.ProfileSample(timeSeconds: t, depthMeters: 0),
      ],
    );
    final result = await service.reparseDive(
      'dive-1',
      parseFn: returning(flat),
    );
    expect(result.errors, isNotEmpty);
    expect(await profileSeries.getSeriesForDive('dive-1'), isEmpty);
    final source = await db.select(db.diveDataSources).getSingle();
    expect(source.maxDepth, 31.5);
    expect(source.lastParsedAt, isNull);
    expect((await db.select(db.dives).getSingle()).maxDepth, 31.5);
  });

  test('refuses a flat profile under a parsed summary that reports depth, '
      'with no stored depth to compare it with', () async {
    await db.customStatement('DELETE FROM dive_profile_series');
    await db.customStatement('UPDATE dive_data_sources SET max_depth = NULL');
    final flat = parsedWith(
      durationSeconds: 2880,
      maxDepthMeters: 31.5,
      samples: [
        for (final t in [0, 600, 2880])
          pigeon.ProfileSample(timeSeconds: t, depthMeters: 0),
      ],
    );
    final result = await service.reparseDive(
      'dive-1',
      parseFn: returning(flat),
    );
    expect(result.errors, isNotEmpty);
    final source = await db.select(db.diveDataSources).getSingle();
    expect(source.lastParsedAt, isNull);
    expect((await db.select(db.dives).getSingle()).maxDepth, 31.5);
  });

  for (final (name, max, avg) in [
    ('maximum', double.nan, 18.2),
    ('average', 31.5, double.infinity),
  ]) {
    test('refuses a summary $name depth that is not a number', () async {
      final parse = parsedWith(
        durationSeconds: 2880,
        maxDepthMeters: max,
        avgDepthMeters: avg,
        samples: [
          pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0),
          pigeon.ProfileSample(timeSeconds: 600, depthMeters: 31.5),
          pigeon.ProfileSample(timeSeconds: 2880, depthMeters: 0),
        ],
      );
      final result = await service.reparseDive(
        'dive-1',
        parseFn: returning(parse),
      );
      expect(result.errors, isNotEmpty);
      await expectUntouched();
    });
  }

  test(
    'refuses a flat profile from a primary source that shares its computer '
    'with another archived source, which still writes the dive summary',
    () async {
      // A second archived source on the same computer means neither owns
      // the profile strand, but the primary still writes the dive's depths.
      final importedAt = DateTime.fromMillisecondsSinceEpoch(nowMs);
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion(
              id: const Value('src-2'),
              diveId: const Value('dive-1'),
              computerId: const Value('comp-1'),
              isPrimary: const Value(false),
              sourceFormat: const Value('dive_computer'),
              maxDepth: const Value(31.5),
              descriptorVendor: const Value('Mares'),
              descriptorProduct: const Value('Smart'),
              descriptorModel: const Value(16),
              rawData: Value(Uint8List.fromList([4, 5, 6])),
              importedAt: Value(importedAt),
              createdAt: Value(importedAt),
            ),
          );
      final flat = parsedWith(
        durationSeconds: 2880,
        maxDepthMeters: 0,
        samples: [
          for (final t in [0, 600, 2880])
            pigeon.ProfileSample(timeSeconds: t, depthMeters: 0),
        ],
      );
      final result = await service.reparseDive(
        'dive-1',
        parseFn: returning(flat),
      );
      expect(result.errors, isNotEmpty);
      final dive = await db.select(db.dives).getSingle();
      expect(dive.maxDepth, 31.5);
      expect(dive.avgDepth, 18.2);
      final primary = await (db.select(
        db.diveDataSources,
      )..where((t) => t.id.equals('src-1'))).getSingle();
      expect(primary.maxDepth, 31.5);
    },
  );

  test('a parse that reads no usable fix clears the source\'s, while the '
      'dive keeps its own', () async {
    await db.customStatement(
      'UPDATE dives SET entry_latitude = 34, entry_longitude = -76',
    );
    await db.customStatement(
      'UPDATE dive_data_sources SET entry_latitude = 34, '
      'entry_longitude = -76, exit_latitude = 34, exit_longitude = -76',
    );
    final parsed =
        parsedWith(
            durationSeconds: 2880,
            maxDepthMeters: 31.5,
            samples: [
              for (final t in [0, 600, 2880])
                pigeon.ProfileSample(
                  timeSeconds: t,
                  depthMeters: t == 600 ? 31.5 : 0,
                ),
            ],
          )
          // No exit fix at all, and an entry fix off the globe.
          ..entryLatitude = 95
          ..entryLongitude = -76;
    final result = await service.reparseDive(
      'dive-1',
      parseFn: returning(parsed),
    );
    expect(result.errors, isEmpty);
    final source = await db.select(db.diveDataSources).getSingle();
    expect(
      (
        source.entryLatitude,
        source.entryLongitude,
        source.exitLatitude,
        source.exitLongitude,
      ),
      (null, null, null, null),
    );
    final dive = await db.select(db.dives).getSingle();
    expect((dive.entryLatitude, dive.entryLongitude), (34, -76));
  });

  test(
    'keeps a stored GPS fix when the parse reads one outside the globe',
    () async {
      await db.customStatement(
        'UPDATE dives SET entry_latitude = 34, entry_longitude = -76',
      );
      final parsed =
          parsedWith(
              durationSeconds: 2880,
              maxDepthMeters: 31.5,
              samples: [
                for (final t in [0, 600, 2880])
                  pigeon.ProfileSample(
                    timeSeconds: t,
                    depthMeters: t == 600 ? 31.5 : 0,
                  ),
              ],
            )
            ..entryLatitude = 95
            ..entryLongitude = -76;
      final result = await service.reparseDive(
        'dive-1',
        parseFn: returning(parsed),
      );
      expect(result.errors, isEmpty);
      final dive = await db.select(db.dives).getSingle();
      expect((dive.entryLatitude, dive.entryLongitude), (34, -76));
    },
  );

  test(
    'replaces an unmarked temperature: only a Save marks a value (#4909)',
    () async {
      await db.customStatement('UPDATE dives SET water_temp = 26');
      final parsed = parsedWith(
        durationSeconds: 2880,
        maxDepthMeters: 31.5,
        samples: [
          for (final t in [0, 600, 2880])
            pigeon.ProfileSample(
              timeSeconds: t,
              depthMeters: t == 600 ? 31.5 : 0,
            ),
        ],
      )..minTemperatureCelsius = 22;
      final preview = await service.previewReparse(
        'dive-1',
        parseFn: returning(parsed),
      );
      expect(preview, isEmpty);
      await service.reparseDive('dive-1', parseFn: returning(parsed));
      final dive = await db.select(db.dives).getSingle();
      expect(dive.waterTemp, 22);
      expect(dive.handSetFields, isNull);
    },
  );

  test('accepts a parse that ends before the stored profile', () async {
    // A parser fix can rightly trim trailing surface samples.
    final shorter = parsedWith(
      durationSeconds: 2400,
      maxDepthMeters: 31.5,
      samples: [
        pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0),
        pigeon.ProfileSample(timeSeconds: 600, depthMeters: 31.5),
        pigeon.ProfileSample(timeSeconds: 2400, depthMeters: 0),
      ],
    );
    final result = await service.reparseDive(
      'dive-1',
      parseFn: returning(shorter),
    );
    expect(result.errors, isEmpty);
    expect((await db.select(db.dives).getSingle()).runtime, 2400);
  });

  test('refuses a profile whose times run backwards', () async {
    final scrambled = parsedWith(
      durationSeconds: 2880,
      maxDepthMeters: 31.5,
      samples: [
        pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0),
        pigeon.ProfileSample(timeSeconds: 600, depthMeters: 31.5),
        pigeon.ProfileSample(timeSeconds: 300, depthMeters: 20),
      ],
    );
    final result = await service.reparseDive(
      'dive-1',
      parseFn: returning(scrambled),
    );
    expect(result.errors, isNotEmpty);
    await expectUntouched();
  });

  test(
    'keeps a valid GPS fix and interpolates depth for a computer bookmark',
    () async {
      await db.customStatement(
        'UPDATE dives SET entry_latitude = 34, entry_longitude = -76',
      );
      final parsed =
          parsedWith(
              durationSeconds: 2880,
              maxDepthMeters: 31.5,
              samples: [
                for (final t in [0, 600, 2880])
                  pigeon.ProfileSample(
                    timeSeconds: t,
                    depthMeters: t == 600 ? 30 : 0,
                  ),
              ],
            )
            ..entryLatitude = -1
            ..entryLongitude = -1
            ..events = [pigeon.DiveEvent(timeSeconds: 300, type: 'bookmark')];
      final result = await service.reparseDive(
        'dive-1',
        parseFn: returning(parsed),
      );
      expect(result.errors, isEmpty);
      final dive = await db.select(db.dives).getSingle();
      expect((dive.entryLatitude, dive.entryLongitude), (34, -76));
      expect((await db.select(db.diveProfileEvents).getSingle()).depth, 15);
    },
  );

  test(
    'keeps an already corrected source clock when replaying the archive',
    () async {
      await db
          .update(db.diveDataSources)
          .write(
            DiveDataSourcesCompanion(
              entryTime: Value(
                DateTime.fromMillisecondsSinceEpoch(storedStartMs),
              ),
            ),
          );
      final parsed =
          parsedWith(
              durationSeconds: 2880,
              maxDepthMeters: 31.5,
              samples: [
                pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0),
                pigeon.ProfileSample(timeSeconds: 600, depthMeters: 31.5),
                pigeon.ProfileSample(timeSeconds: 2880, depthMeters: 0),
              ],
            )
            ..dateTimeYear = 1970
            ..dateTimeMonth = 1
            ..dateTimeDay = 2;
      final result = await service.reparseDive(
        'dive-1',
        parseFn: returning(parsed),
      );
      expect(result.errors, isEmpty);
      final source = await db.select(db.diveDataSources).getSingle();
      expect(source.entryTime?.millisecondsSinceEpoch, storedStartMs);
      expect((await db.select(db.dives).getSingle()).entryTime, storedStartMs);
    },
  );

  test(
    'leaves the dive intact if the raw bytes change while parsing',
    () async {
      final parsed = parsedWith(
        durationSeconds: 2880,
        maxDepthMeters: 31.5,
        samples: [
          pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0),
          pigeon.ProfileSample(timeSeconds: 600, depthMeters: 31.5),
          pigeon.ProfileSample(timeSeconds: 2880, depthMeters: 0),
        ],
      );
      final result = await service.reparseDive(
        'dive-1',
        parseFn: (_, _, _, _) async {
          await db.customStatement(
            "UPDATE dive_data_sources SET raw_data = X'0405'",
          );
          return parsed;
        },
      );
      expect(result.errors.single, contains('changed while'));
      expect((await db.select(db.diveDataSources).getSingle()).rawData, [4, 5]);
      await expectUntouched();
    },
  );

  test(
    'replaces archived events, so one the parser no longer reads goes',
    () async {
      await db.customStatement(
        "INSERT INTO dive_profile_events (id,dive_id,timestamp,event_type,depth,created_at) "
        "VALUES ('bookmark','dive-1',300,'bookmark',15,100), "
        "('alarm','dive-1',600,'ascentRateWarning',31.5,100)",
      );
      final parsed = parsedWith(
        durationSeconds: 2880,
        maxDepthMeters: 31.5,
        samples: [
          pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0),
          pigeon.ProfileSample(timeSeconds: 600, depthMeters: 31.5),
          pigeon.ProfileSample(timeSeconds: 2880, depthMeters: 0),
        ],
      )..events = [pigeon.DiveEvent(timeSeconds: 300, type: 'bookmark')];
      for (var run = 0; run < 2; run++) {
        final result = await service.reparseDive(
          'dive-1',
          parseFn: returning(parsed),
        );
        expect(result.errors, isEmpty);
        final events = await db.select(db.diveProfileEvents).get();
        expect(
          [for (final e in events) (e.timestamp, e.eventType, e.depth)],
          [(300, 'bookmark', 15.75)],
        );
      }
    },
  );

  group('isEmptyParse', () {
    test('is true for a parse with no samples', () {
      expect(
        isEmptyParse(
          parsedWith(durationSeconds: 2880, maxDepthMeters: 31, samples: []),
        ),
        isTrue,
      );
    });

    test('is true for a parse with samples but no duration', () {
      expect(
        isEmptyParse(
          parsedWith(
            durationSeconds: 0,
            maxDepthMeters: 31,
            samples: [pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0)],
          ),
        ),
        isTrue,
      );
    });

    test('is false for a parse with samples and a duration', () {
      expect(
        isEmptyParse(
          parsedWith(
            durationSeconds: 60,
            maxDepthMeters: 5,
            samples: [pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0)],
          ),
        ),
        isFalse,
      );
    });
  });

  group('ReparseService with an empty parse (issue #3368)', () {
    test('applyParsedUpdate throws and writes nothing', () async {
      await expectLater(
        service.applyParsedUpdate(
          diveId: 'dive-1',
          sourceRowId: 'src-1',
          parsed: emptyParse,
          descriptorVendor: 'Mares',
          descriptorProduct: 'Smart',
          descriptorModel: 16,
          libdivecomputerVersion: '0.10.0',
        ),
        throwsA(isA<EmptyParseException>()),
      );
      await expectUntouched();
    });

    test('a parse with a header but no samples keeps the profile', () async {
      await expectLater(
        service.applyParsedUpdate(
          diveId: 'dive-1',
          sourceRowId: 'src-1',
          parsed: parsedWith(
            durationSeconds: 2880,
            maxDepthMeters: 31.5,
            samples: const [],
          ),
          descriptorVendor: 'Mares',
          descriptorProduct: 'Smart',
          descriptorModel: 16,
          libdivecomputerVersion: '0.10.0',
        ),
        throwsA(isA<EmptyParseException>()),
      );
      await expectUntouched();
    });

    test('reparseDive reports it as an error', () async {
      final result = await service.reparseDive(
        'dive-1',
        parseFn: returning(emptyParse),
      );
      expect(result.errors, hasLength(1));
      expect(result.errors.single, contains('no dive data'));
      await expectUntouched();
    });
  });
}
