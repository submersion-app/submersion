import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/divers/data/repositories/diver_weight_entry_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver_weight_entry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late DiverWeightEntryRepository repository;

  const diverId = 'diver-1';

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    // SyncRepository resolves the DatabaseService singleton for HLC stamping
    // and deletion tombstones; point it at the same in-memory db.
    DatabaseService.instance.setTestDatabase(db);
    repository = DiverWeightEntryRepository(db);
    await db
        .into(db.divers)
        .insert(
          DiversCompanion(
            id: const Value(diverId),
            name: const Value('Eric'),
            createdAt: Value(DateTime.now().millisecondsSinceEpoch),
            updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
          ),
        );
  });

  tearDown(() async {
    DatabaseService.instance.resetForTesting();
    await db.close();
  });

  DiverWeightEntry entry(DateTime measuredAt, double weightKg) =>
      DiverWeightEntry(
        id: '',
        diverId: diverId,
        measuredAt: measuredAt,
        weightKg: weightKg,
        createdAt: measuredAt,
        updatedAt: measuredAt,
      );

  test(
    'createEntry persists and getEntriesForDiver orders newest first',
    () async {
      await repository.createEntry(entry(DateTime(2025, 1, 1), 80.0));
      await repository.createEntry(entry(DateTime(2026, 1, 1), 82.0));
      await repository.createEntry(entry(DateTime(2024, 1, 1), 78.0));

      final entries = await repository.getEntriesForDiver(diverId);
      expect(entries, hasLength(3));
      expect(entries.map((e) => e.weightKg).toList(), [82.0, 80.0, 78.0]);
      expect(entries.first.diverId, diverId);
    },
  );

  test('createEntry stamps an hlc via markRecordPending', () async {
    final created = await repository.createEntry(
      entry(DateTime(2026, 1, 1), 82.0),
    );
    final row = await db
        .customSelect(
          'SELECT hlc FROM diver_weight_entries WHERE id = ?',
          variables: [Variable.withString(created.id)],
        )
        .getSingle();
    expect(row.read<String?>('hlc'), isNotNull);
  });

  test('latestEntry returns newest by measuredAt', () async {
    await repository.createEntry(entry(DateTime(2025, 6, 1), 81.0));
    await repository.createEntry(entry(DateTime(2026, 6, 1), 83.5));
    final latest = await repository.latestEntry(diverId);
    expect(latest!.weightKg, 83.5);
  });

  test('of two entries for one day, the one changed last is first', () async {
    final day = DateTime(2026, 6, 1);
    await repository.createEntry(entry(day, 81.0));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await repository.createEntry(entry(day, 83.5));

    final entries = await repository.getEntriesForDiver(diverId);
    expect(entries.map((e) => e.weightKg), [83.5, 81.0]);
    expect((await repository.latestEntry(diverId))!.weightKg, 83.5);
  });

  test(
    'a weight of a day wins over one stored earlier with its time',
    () async {
      // The released version stored the time of day, as a device still on it
      // does.
      await db
          .into(db.diverWeightEntries)
          .insert(
            DiverWeightEntriesCompanion.insert(
              id: 'zz-released',
              diverId: diverId,
              measuredAt: DateTime(2026, 6, 1, 8).millisecondsSinceEpoch,
              weightKg: 80,
              createdAt: 1,
              updatedAt: 1,
            ),
          );
      await repository.createEntry(entry(DateTime(2026, 6, 1), 82.0));
      await repository.createEntry(entry(DateTime(2026, 5, 31), 79.0));

      final entries = await repository.getEntriesForDiver(diverId);
      expect(entries.map((e) => e.weightKg), [82.0, 80.0, 79.0]);
      expect((await repository.latestEntry(diverId))!.weightKg, 82.0);
      expect(
        (await repository.entryAtOrBefore(
          diverId,
          DateTime(2026, 6, 1, 14),
        ))!.weightKg,
        82.0,
      );
    },
  );

  test('latestEntry returns null with no entries', () async {
    expect(await repository.latestEntry(diverId), isNull);
  });

  test(
    'entryAtOrBefore keeps a later measurement off historical dives',
    () async {
      await repository.createEntry(entry(DateTime(2024, 1, 1), 78.0));
      await repository.createEntry(entry(DateTime(2026, 1, 1), 84.0));

      final historical = await repository.entryAtOrBefore(
        diverId,
        DateTime(2025, 1, 1),
      );
      expect(historical!.weightKg, 78.0);
    },
  );

  test('a weight stored with its time counts for its whole day', () async {
    // The released version stored the time of day it was logged at.
    await repository.createEntry(entry(DateTime(2026, 5, 1), 78.0));
    await repository.createEntry(entry(DateTime(2026, 6, 1, 18), 82.0));
    await repository.createEntry(entry(DateTime(2026, 6, 2), 90.0));

    Future<double?> at(DateTime start) async =>
        (await repository.entryAtOrBefore(diverId, start))?.weightKg;
    expect(await at(DateTime(2026, 6, 1, 10)), 82.0);
    expect(await at(DateTime(2026, 6, 1, 10).toUtc()), 82.0);
    expect(await at(DateTime(2026, 5, 31, 23)), 78.0);
    expect(await at(DateTime(2026, 4, 30, 23)), isNull);
  });

  test('updateEntry rewrites values', () async {
    final created = await repository.createEntry(
      entry(DateTime(2026, 1, 1), 82.0),
    );
    await repository.updateEntry(
      created.copyWith(weightKg: 79.5, heightCm: 181.0),
    );
    final entries = await repository.getEntriesForDiver(diverId);
    expect(entries.single.weightKg, 79.5);
    expect(entries.single.heightCm, 181.0);
  });

  test('createEntry preserves an explicit id', () async {
    final created = await repository.createEntry(
      entry(DateTime(2026, 1, 1), 82.0).copyWith(id: 'fixed-id'),
    );
    expect(created.id, 'fixed-id');
  });

  test('createEntry surfaces FK violations for unknown divers', () async {
    expect(
      () => repository.createEntry(
        entry(DateTime(2026, 1, 1), 82.0).copyWith(diverId: 'nobody'),
      ),
      throwsA(anything),
    );
  });

  test('deleteEntry removes the row and writes a deletion tombstone', () async {
    final created = await repository.createEntry(
      entry(DateTime(2026, 1, 1), 82.0),
    );
    await repository.deleteEntry(created.id);

    expect(await repository.getEntriesForDiver(diverId), isEmpty);
    final tombstones = await db
        .customSelect(
          'SELECT * FROM deletion_log WHERE record_id = ?',
          variables: [Variable.withString(created.id)],
        )
        .get();
    expect(tombstones, isNotEmpty);
  });
}
