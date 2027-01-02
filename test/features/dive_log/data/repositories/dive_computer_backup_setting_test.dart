import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart'
    as domain;
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';

import '../../../../helpers/test_database.dart';

/// A dive computer's backup mark (issue #6410) is synced with the rest of
/// the record, and its card writes it on its own.
void main() {
  late DiveComputerRepository repository;
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncClock.instance.reset);
    repository = DiveComputerRepository();
  });
  tearDown(tearDownTestDatabase);

  Future<domain.DiveComputer> createComputer({bool isBackup = false}) {
    final now = DateTime(2026, 1, 1);
    return repository.createComputer(
      domain.DiveComputer(
        id: 'c1',
        name: 'Petrel',
        isBackup: isBackup,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  test('a new computer is no backup unless it says so', () async {
    await createComputer();
    expect((await repository.getComputerById('c1'))!.isBackup, isFalse);
  });

  test('creating and updating a computer keep the mark', () async {
    await createComputer(isBackup: true);
    final stored = (await repository.getComputerById('c1'))!;
    expect(stored.isBackup, isTrue);

    await repository.updateComputer(stored.copyWith(name: 'Petrel 3'));
    expect((await repository.getComputerById('c1'))!.isBackup, isTrue);

    await repository.updateComputer(stored.copyWith(isBackup: false));
    expect((await repository.getComputerById('c1'))!.isBackup, isFalse);
  });

  test('setBackup writes the mark alone and marks the record for '
      'sync', () async {
    await createComputer();
    await (db.update(db.diveComputers)..where((t) => t.id.equals('c1'))).write(
      const DiveComputersCompanion(diveCount: Value(42)),
    );
    await db.customStatement('DELETE FROM sync_records');

    await repository.setBackup('c1', true);

    final row = await db.select(db.diveComputers).getSingle();
    expect(row.isBackup, isTrue);
    expect(row.diveCount, 42);
    final pending = await (db.select(
      db.syncRecords,
    )..where((r) => r.entityType.equals('diveComputers'))).get();
    expect(pending.map((r) => r.recordId), ['c1']);
  });

  test('the notifier writes the mark and the computer reads back with '
      'it', () async {
    await createComputer();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final provider = diveComputerByIdProvider('c1');
    expect((await container.read(provider.future))!.isBackup, isFalse);

    await container
        .read(diveComputerNotifierProvider.notifier)
        .setBackup('c1', true);

    expect((await container.read(provider.future))!.isBackup, isTrue);
  });
}
