import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_batch_service.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';

/// A re-parse records the libdivecomputer version that parsed the bytes
/// this time, as a download records the one it parsed with, beside the
/// parse time it stamps.
void main() {
  late AppDatabase db;
  final nowMs = DateTime.utc(2026, 12, 12, 9).millisecondsSinceEpoch;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('dive-1'),
            diveDateTime: Value(nowMs),
            notes: const Value(''),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion(
            id: const Value('comp-1'),
            name: const Value('Perdix 2'),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    final now = DateTime.fromMillisecondsSinceEpoch(nowMs);
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: const Value('src-1'),
            diveId: const Value('dive-1'),
            computerId: const Value('comp-1'),
            isPrimary: const Value(true),
            sourceFormat: const Value('dive_computer'),
            descriptorVendor: const Value('Shearwater'),
            descriptorProduct: const Value('Perdix 2'),
            descriptorModel: const Value(0),
            libdivecomputerVersion: const Value('0.8.0'),
            rawData: Value(Uint8List.fromList(List.filled(16, 0xAB))),
            importedAt: Value(now),
            createdAt: Value(now),
          ),
        );
  });

  tearDown(() => db.close());

  Future<pigeon.ParsedDive> parseAt(double maxDepth) => Future.value(
    pigeon.ParsedDive(
      fingerprint: 'fp',
      dateTimeYear: 2026,
      dateTimeMonth: 12,
      dateTimeDay: 12,
      dateTimeHour: 9,
      dateTimeMinute: 0,
      dateTimeSecond: 0,
      maxDepthMeters: maxDepth,
      avgDepthMeters: 12.0,
      durationSeconds: 1800,
      samples: [
        pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0.0),
        pigeon.ProfileSample(timeSeconds: 60, depthMeters: maxDepth),
      ],
      tanks: const [],
      gasMixes: const [],
      events: const [],
    ),
  );

  Future<pigeon.ParsedDive> parse(String _, String _, int _, Uint8List _) =>
      parseAt(20.0);

  Future<String?> recorded() async => (await (db.select(
    db.diveDataSources,
  )..where((t) => t.id.equals('src-1'))).getSingle()).libdivecomputerVersion;

  test('records the version this build parsed with', () async {
    final service = ReparseService(
      db: db,
      libdivecomputerVersionLoader: () async => '0.9.1',
    );

    final result = await service.reparseDive('dive-1', parseFn: parse);

    expect(result.errors, isEmpty);
    expect(await recorded(), '0.9.1');
  });

  test('keeps the stored version when the build\'s cannot be read', () async {
    final service = ReparseService(
      db: db,
      libdivecomputerVersionLoader: () async => throw StateError('no plugin'),
    );

    await service.reparseDive('dive-1', parseFn: parse);

    expect(await recorded(), '0.8.0');
  });

  test('a batch reads the version again after a failed read', () async {
    var reads = 0;
    final batch = ReparseBatchService(
      ReparseService(
        db: db,
        libdivecomputerVersionLoader: () async {
          reads++;
          if (reads == 1) throw StateError('plugin not ready');
          return '0.9.1';
        },
      ),
    );

    await batch.reparseSingleDive('dive-1', parseFn: parse);
    expect(await recorded(), '0.8.0');
    // A parse that changes the reading, so the row is written again.
    await batch.reparseSingleDive(
      'dive-1',
      parseFn: (_, _, _, _) => parseAt(21.0),
    );

    expect(await recorded(), '0.9.1');
  });

  test('keeps the stored version with no loader', () async {
    await ReparseService(db: db).reparseDive('dive-1', parseFn: parse);

    expect(await recorded(), '0.8.0');
  });
}
