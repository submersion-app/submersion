import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// A dive computer's sidemount stand-in setting (issue #5484) is synced with
/// the rest of the record, and the setting's card writes it on its own.
void main() {
  late DiveComputerRepository repository;
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveComputerRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<domain.DiveComputer> createComputer() {
    final now = DateTime(2026, 1, 1);
    return repository.createComputer(
      domain.DiveComputer(
        id: 'g2hud',
        name: 'Galileo G2 HUD',
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  test('a new computer has the setting off', () async {
    final created = await createComputer();
    expect(created.sidemountStandIn, isFalse);
    expect(created.standInSetting, isNull);
  });

  test('updateComputer persists the setting', () async {
    final created = await createComputer();
    await repository.updateComputer(
      created.copyWith(
        sidemountStandIn: true,
        standInRealSlot: 1,
        standInLeftSlot: 1,
      ),
    );
    final reloaded = await repository.getComputerById(created.id);
    expect(reloaded?.standInSetting, (realSlot: 1, leftSlot: 1));
  });

  test('setSidemountStandIn writes the setting alone and marks the record '
      'for sync', () async {
    addTearDown(SyncClock.instance.reset);
    final created = await createComputer();
    await (db.update(db.diveComputers)..where((t) => t.id.equals(created.id)))
        .write(const DiveComputersCompanion(diveCount: Value(42)));
    await db.customStatement('DELETE FROM sync_records');

    await repository.setSidemountStandIn(
      created.id,
      enabled: true,
      realSlot: 1,
      leftSlot: 0,
    );

    final row = await (db.select(
      db.diveComputers,
    )..where((t) => t.id.equals(created.id))).getSingle();
    expect(row.sidemountStandIn, isTrue);
    expect(row.standInRealSlot, 1);
    expect(row.standInLeftSlot, 0);
    expect(row.diveCount, 42);
    final pending =
        await (db.select(db.syncRecords)..where(
              (r) =>
                  r.entityType.equals('diveComputers') &
                  r.recordId.equals(created.id),
            ))
            .get();
    expect(pending, isNotEmpty);

    await repository.setSidemountStandIn(
      created.id,
      enabled: false,
      realSlot: 1,
      leftSlot: 0,
    );
    final off = await repository.getComputerById(created.id);
    expect(off?.standInSetting, isNull);
    // The picks are kept for the next time it is turned on.
    expect(off?.standInRealSlot, 1);
  });
}
