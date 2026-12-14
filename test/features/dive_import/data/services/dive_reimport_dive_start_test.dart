import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';

import '../../../../helpers/test_database.dart';

/// A backup taken before v443 can hold a filled dive's planned start beside
/// the computer's entry time (issue #5702). The import starts such a dive at
/// its entry time, as every peer's sync apply does, so a resync from that
/// same file must not put the planned start back: this device would then
/// list the dive at the guess while every other one lists it at the entry.
void main() {
  late AppDatabase db;
  late DiveReimportService service;

  setUp(() async {
    db = await setUpTestDatabase();
    service = DiveReimportService(db: db);
  });

  tearDown(tearDownTestDatabase);

  const diveId = 'dive-1';
  final planned = DateTime.utc(2026, 12, 13, 9, 1);
  final dived = DateTime.utc(2026, 12, 13, 8, 38);
  const runtime = Duration(minutes: 41);

  /// The dive as the import left it: started at its entry time.
  Future<void> seedDive() async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: diveId,
            diveDateTime: dived.millisecondsSinceEpoch,
            entryTime: Value(dived.millisecondsSinceEpoch),
            exitTime: Value(dived.add(runtime).millisecondsSinceEpoch),
            runtime: Value(runtime.inSeconds),
            maxDepth: const Value(18.0),
            createdAt: 1000,
            updatedAt: 1000,
          ),
        );
    final at = DateTime.utc(2026, 12, 13);
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: const Value('src-1'),
            diveId: const Value(diveId),
            isPrimary: const Value(true),
            sourceFormat: const Value('uddf'),
            sourceFileName: const Value('backup.uddf'),
            entryTime: Value(dived),
            exitTime: Value(dived.add(runtime)),
            duration: Value(runtime.inSeconds),
            maxDepth: const Value(18.0),
            importedAt: Value(at),
            createdAt: Value(at),
          ),
        );
  }

  /// The backup's dive: the planned start beside the computer's entry.
  Map<String, dynamic> fileDive() => {
    'dateTime': planned,
    'entryTime': dived,
    'runtime': runtime,
    'maxDepth': 20.0,
  };

  test('a resync from an older backup keeps the dive at its entry '
      'time', () async {
    await seedDive();

    final result = await service.applyReimport(
      diveId: diveId,
      diveData: fileDive(),
      now: DateTime(2026, 12, 13, 12),
    );

    expect(result.updated, isTrue);
    final row = await (db.select(
      db.dives,
    )..where((t) => t.id.equals(diveId))).getSingle();
    expect(row.maxDepth, 20.0, reason: 'the resync must have written');
    expect(row.diveDateTime, dived.millisecondsSinceEpoch);
    expect(row.entryTime, dived.millisecondsSinceEpoch);
  });

  test('a resync puts the exit at the entry time plus the runtime', () async {
    await seedDive();

    await service.applyReimport(
      diveId: diveId,
      diveData: fileDive(),
      now: DateTime(2026, 12, 13, 12),
    );

    final row = await (db.select(
      db.dives,
    )..where((t) => t.id.equals(diveId))).getSingle();
    expect(row.exitTime, dived.add(runtime).millisecondsSinceEpoch);
    final source = await (db.select(
      db.diveDataSources,
    )..where((t) => t.id.equals('src-1'))).getSingle();
    expect(
      source.exitTime?.millisecondsSinceEpoch,
      dived.add(runtime).millisecondsSinceEpoch,
    );
  });

  test('the repair is filed with the resync, never as an edit of its '
      'own', () async {
    await seedDive();
    final seeded = await db
        .customSelect(
          'SELECT COALESCE(MAX(id), 0) AS id FROM change_log_events',
        )
        .getSingle();

    await service.applyReimport(
      diveId: diveId,
      diveData: fileDive(),
      now: DateTime(2026, 12, 13, 12),
    );

    final written = await db
        .customSelect(
          'SELECT operation_id FROM change_log_events '
          'WHERE id > ? AND record_id = ?',
          variables: [
            Variable<int>(seeded.read<int>('id')),
            const Variable<String>(diveId),
          ],
        )
        .get();
    expect(written, isNotEmpty, reason: 'the resync must be logged');
    expect({
      for (final row in written) row.read<String?>('operation_id'),
    }, hasLength(1));
    expect(written.first.read<String?>('operation_id'), isNotNull);
  });

  /// A dive the file matches value for value but for its start, which is
  /// [start], beside a second computer at the same zero: that keeps the
  /// resync off the cylinders and profile, whose writes would queue the
  /// dive anyway.
  Future<void> seedTwoComputerDive({
    required DateTime start,
    DateTime? entry,
    String? handSetFields,
  }) async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: diveId,
            diveDateTime: start.millisecondsSinceEpoch,
            entryTime: Value((entry ?? dived).millisecondsSinceEpoch),
            exitTime: Value(
              (entry ?? dived).add(runtime).millisecondsSinceEpoch,
            ),
            runtime: Value(runtime.inSeconds),
            maxDepth: const Value(20.0),
            handSetFields: Value(handSetFields),
            createdAt: 1000,
            updatedAt: 1000,
          ),
        );
    final at = DateTime.utc(2026, 12, 13);
    for (final (id, primary, depth) in [
      ('src-1', true, 20.0),
      ('src-2', false, 19.0),
    ]) {
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion(
              id: Value(id),
              diveId: const Value(diveId),
              isPrimary: Value(primary),
              sourceFormat: const Value('uddf'),
              sourceFileName: Value('$id.uddf'),
              entryTime: Value(entry ?? dived),
              exitTime: Value((entry ?? dived).add(runtime)),
              duration: Value(runtime.inSeconds),
              maxDepth: Value(depth),
              importedAt: Value(at),
              createdAt: Value(at),
            ),
          );
    }
  }

  Future<List<SyncRecord>> pendingDiveRecords() =>
      (db.select(db.syncRecords)..where(
            (t) =>
                t.entityType.equals('dives') &
                t.recordId.equals(diveId) &
                t.syncStatus.equals('pending'),
          ))
          .get();

  Future<Dive> storedDive() =>
      (db.select(db.dives)..where((t) => t.id.equals(diveId))).getSingle();

  test('a repair made by a resync that changes nothing else is queued '
      'for sync', () async {
    // The dive still holds the old shape and the file carries the same
    // values, so the resync itself writes nothing: only the repair moves
    // the start, and peers must hear of it.
    await seedTwoComputerDive(start: planned);

    await service.applyReimport(
      diveId: diveId,
      diveData: fileDive(),
      now: DateTime(2026, 12, 13, 12),
    );

    expect((await storedDive()).diveDateTime, dived.millisecondsSinceEpoch);
    expect(await pendingDiveRecords(), hasLength(1));
  });

  // The rung or the import already started the dive at its entry; a file
  // that holds only the old shape of that start changes nothing, so the
  // dive keeps its clock (issue #5529) and its History lists no edit.
  test('a resync from an older backup leaves a repaired dive '
      'alone', () async {
    await seedTwoComputerDive(start: dived);
    final before = await storedDive();
    final seeded = await db
        .customSelect(
          'SELECT COALESCE(MAX(id), 0) AS id FROM change_log_events',
        )
        .getSingle();

    await service.applyReimport(
      diveId: diveId,
      diveData: fileDive(),
      now: DateTime(2026, 12, 13, 12),
    );

    final after = await storedDive();
    expect(after.diveDateTime, dived.millisecondsSinceEpoch);
    expect(after.hlc, before.hlc);
    expect(await pendingDiveRecords(), isEmpty);
    final logged = await db
        .customSelect(
          'SELECT COUNT(*) AS n FROM change_log_events '
          "WHERE id > ? AND record_id = ? AND table_name = 'dives'",
          variables: [
            Variable<int>(seeded.read<int>('id')),
            const Variable<String>(diveId),
          ],
        )
        .getSingle();
    expect(logged.read<int>('n'), 0);
  });

  // A start the diver set by hand stays where they put it. The editor
  // writes it to both columns, so it never has the shape the repair reads.
  // Its sources record it too, so only the stored mark keeps it.
  test('a resync keeps a start set by hand', () async {
    final byHand = DateTime.utc(2026, 12, 13, 8, 50);
    await seedTwoComputerDive(
      start: byHand,
      entry: byHand,
      handSetFields: '["entryTime"]',
    );

    await service.applyReimport(
      diveId: diveId,
      diveData: fileDive(),
      now: DateTime(2026, 12, 13, 12),
    );

    final after = await storedDive();
    expect(after.diveDateTime, byHand.millisecondsSinceEpoch);
    expect(after.entryTime, byHand.millisecondsSinceEpoch);
  });
}
