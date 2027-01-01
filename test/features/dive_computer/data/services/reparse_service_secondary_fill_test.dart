import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';

/// A re-parse of a source that is not the dive's primary fills the dive's
/// empty water temperature and deco settings from what it reads, as a
/// download of that source fills them and as a peer fills the water
/// temperature from an inbound source row.
void main() {
  late AppDatabase db;
  final nowMs = DateTime.utc(2026, 12, 10, 9).millisecondsSinceEpoch;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('dive-1'),
            diveDateTime: Value(nowMs),
            diveMode: const Value('oc'),
            notes: const Value(''),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    for (final id in ['comp-1', 'comp-2']) {
      await db
          .into(db.diveComputers)
          .insert(
            DiveComputersCompanion(
              id: Value(id),
              name: Value(id),
              createdAt: Value(nowMs),
              updatedAt: Value(nowMs),
            ),
          );
    }
    final now = DateTime.fromMillisecondsSinceEpoch(nowMs);
    for (final (id, computer, primary) in [
      ('src-1', 'comp-1', true),
      ('src-2', 'comp-2', false),
    ]) {
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion(
              id: Value(id),
              diveId: const Value('dive-1'),
              computerId: Value(computer),
              isPrimary: Value(primary),
              sourceFormat: const Value('dive_computer'),
              importedAt: Value(now),
              createdAt: Value(now),
            ),
          );
    }
  });

  tearDown(() => db.close());

  /// The secondary computer's reading: 18 degrees and GF 30/70.
  pigeon.ParsedDive parse() => pigeon.ParsedDive(
    fingerprint: 'fp',
    dateTimeYear: 2026,
    dateTimeMonth: 12,
    dateTimeDay: 10,
    dateTimeHour: 9,
    dateTimeMinute: 0,
    dateTimeSecond: 0,
    maxDepthMeters: 20.0,
    avgDepthMeters: 12.0,
    durationSeconds: 1800,
    minTemperatureCelsius: 18.0,
    gfLow: 30,
    gfHigh: 70,
    samples: [
      pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0.0),
      pigeon.ProfileSample(timeSeconds: 900, depthMeters: 20.0),
      pigeon.ProfileSample(timeSeconds: 1800, depthMeters: 0.0),
    ],
    tanks: const [],
    gasMixes: const [],
    events: const [],
  );

  Future<void> reparseSecondary() => ReparseService(db: db).applyParsedUpdate(
    diveId: 'dive-1',
    sourceRowId: 'src-2',
    parsed: parse(),
    descriptorVendor: 'Shearwater',
    descriptorProduct: 'Teric',
    descriptorModel: 0,
    libdivecomputerVersion: null,
    registerTransmitters: false,
  );

  Future<Dive> dive() =>
      (db.select(db.dives)..where((t) => t.id.equals('dive-1'))).getSingle();

  Future<void> updateDive(DivesCompanion values) =>
      (db.update(db.dives)..where((t) => t.id.equals('dive-1'))).write(values);

  group('water temperature', () {
    test('a dive with none takes the secondary source\'s', () async {
      await reparseSecondary();

      expect((await dive()).waterTemp, 18.0);
      final staged = {
        for (final r in await db.select(db.syncRecords).get())
          if (r.entityType == 'dives') r.recordId,
      };
      expect(staged, contains('dive-1'));
    });

    test('a combined dive with no primary source takes it too', () async {
      await db.customStatement('UPDATE dive_data_sources SET is_primary = 0');

      await reparseSecondary();

      expect((await dive()).waterTemp, 18.0);
    });

    test('a dive that has one keeps it', () async {
      await updateDive(const DivesCompanion(waterTemp: Value(24.0)));

      await reparseSecondary();

      expect((await dive()).waterTemp, 24.0);
    });

    test('a temperature the diver cleared by hand stays cleared', () async {
      await updateDive(
        const DivesCompanion(handSetFields: Value('["waterTemp"]')),
      );

      await reparseSecondary();

      expect((await dive()).waterTemp, isNull);
    });
  });

  group('deco settings', () {
    test('a dive with none takes the secondary source\'s', () async {
      await reparseSecondary();

      final row = await dive();
      expect(row.gradientFactorLow, 30);
      expect(row.gradientFactorHigh, 70);
    });

    test('a dive that has any keeps all of its own', () async {
      await updateDive(const DivesCompanion(decoAlgorithm: Value('vpm-b')));

      await reparseSecondary();

      final row = await dive();
      expect(row.gradientFactorLow, isNull);
      expect(row.gradientFactorHigh, isNull);
      expect(row.decoAlgorithm, 'vpm-b');
    });

    test('a setting the diver cleared by hand stays cleared', () async {
      await updateDive(
        const DivesCompanion(handSetFields: Value('["gradientFactorLow"]')),
      );

      await reparseSecondary();

      final row = await dive();
      expect(row.gradientFactorLow, isNull);
      expect(row.gradientFactorHigh, 70);
    });
  });
}
