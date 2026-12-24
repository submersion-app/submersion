import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_batch_service.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';

/// A downloaded cylinder the diver changed to Surface Supply stays a hose
/// with no cylinder data through a re-parse, even when the computer reports
/// a size and pressures for it (issue #5753).
void main() {
  late AppDatabase db;
  final nowMs = DateTime.utc(2026, 12, 19, 9).millisecondsSinceEpoch;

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
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion(
            id: const Value('comp-1'),
            name: const Value('D5'),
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
            descriptorVendor: const Value('Suunto'),
            descriptorProduct: const Value('D5'),
            descriptorModel: const Value(0),
            rawData: Value(Uint8List.fromList(List.filled(64, 0xAB))),
            importedAt: Value(now),
            createdAt: Value(now),
          ),
        );
    // The computer's one cylinder, which the diver made the hose.
    await db
        .into(db.diveTanks)
        .insert(
          const DiveTanksCompanion(
            id: Value('tank-0'),
            diveId: Value('dive-1'),
            computerId: Value('comp-1'),
            o2Percent: Value(21.0),
            tankOrder: Value(0),
            sourceTankIndex: Value(0),
            tankRole: Value('surfaceSupply'),
          ),
        );
  });

  tearDown(() => db.close());

  pigeon.ParsedDive parse({int? serial}) => pigeon.ParsedDive(
    fingerprint: 'fp',
    dateTimeYear: 2026,
    dateTimeMonth: 12,
    dateTimeDay: 19,
    dateTimeHour: 9,
    dateTimeMinute: 0,
    dateTimeSecond: 0,
    maxDepthMeters: 2.0,
    avgDepthMeters: 1.5,
    durationSeconds: 1800,
    diveMode: 'oc',
    samples: [
      for (var m = 0; m < 30; m++)
        pigeon.ProfileSample(
          timeSeconds: m * 60,
          depthMeters: m == 0 ? 0.0 : 1.5,
          pressureBar: 200.0 - m,
          tankIndex: 0,
          tankPressuresBar: [200.0 - m],
          gasMixIndex: 0,
        ),
    ],
    tanks: [
      pigeon.TankInfo(
        index: 0,
        gasMixIndex: 0,
        volumeLiters: 12.0,
        startPressureBar: 200.0,
        endPressureBar: 171.0,
        transmitterSerial: serial,
      ),
    ],
    gasMixes: [pigeon.GasMix(index: 0, o2Percent: 21.0, hePercent: 0.0)],
    events: const [],
  );

  test('reparse keeps a hose row empty', () async {
    final result = await ReparseBatchService(
      ReparseService(db: db),
      scheduleRefresh: (_) {},
    ).run(['dive-1'], parseFn: (_, _, _, _) async => parse());

    expect(result.failures, isEmpty);
    final row = await (db.select(
      db.diveTanks,
    )..where((t) => t.id.equals('tank-0'))).getSingle();
    expect(row.tankRole, 'surfaceSupply');
    expect(row.volume, isNull);
    expect(row.startPressure, isNull);
    expect(row.endPressure, isNull);
    // The computer's cylinder is the hose: no copy of it is added.
    expect(await db.select(db.diveTanks).get(), hasLength(1));
  });

  test('a transmitter the hose no longer names adds no cylinder', () async {
    // Converting the row cleared its serial; the computer still reports it.
    final result = await ReparseBatchService(
      ReparseService(db: db),
      scheduleRefresh: (_) {},
    ).run(['dive-1'], parseFn: (_, _, _, _) async => parse(serial: 109623));

    expect(result.failures, isEmpty);
    final rows = await db.select(db.diveTanks).get();
    expect(rows, hasLength(1));
    expect(rows.single.tankRole, 'surfaceSupply');
    expect(rows.single.transmitterSerial, isNull);
  });
}
