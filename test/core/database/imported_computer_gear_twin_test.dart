import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_computer_gear_identity.dart';
import 'package:submersion/core/database/open_check/open_check_store.dart';

/// The #1288 self-heal registers computers named by file-imported dives with a
/// raw INSERT OR IGNORE, bypassing createComputer and therefore the gear-twin
/// hook there. It needs its own mint. Since #3676 a computer never exists
/// without its Equipment item (deleting the item deletes the computer), so a
/// computer that lost its item, here by a raw delete, gets it back from the
/// device gear heal at the next open that owes repairs (#6053). Raw writes do
/// not mark them as owed, as an import or a sync does, so the test does.
void main() {
  late Directory tempDir;
  late File dbFile;

  setUp(() async {
    // A file-backed database, because the heal runs in beforeOpen and this
    // needs several opens of the same data. An in-memory database cannot be
    // reopened and would lose its rows anyway.
    tempDir = await Directory.systemTemp.createTemp('gear_twin_heal_');
    dbFile = File('${tempDir.path}/test.db');
  });
  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('the heal mints a twin, and a computer that lost it gets it back at '
      'the next open that owes repairs (#3676)', () async {
    final t = DateTime.now().millisecondsSinceEpoch;

    // Open once to create the schema, and seed a file-imported dive that names
    // a computer with no registry row behind it.
    final first = AppDatabase(NativeDatabase(dbFile));
    await first.customStatement(
      'INSERT INTO dives (id, dive_computer_model, dive_date_time, '
      'created_at, updated_at) '
      "VALUES ('dive1', 'Perdix 2', 1, ?, ?)",
      [t, t],
    );
    await OpenCheckStore.setRepairsOwed(first, true);
    await first.close();

    // Reopen: beforeOpen runs the heal against that dive.
    final second = AppDatabase(NativeDatabase(dbFile));
    final registered = await second
        .customSelect('SELECT id, equipment_id FROM dive_computers')
        .get();
    expect(registered, hasLength(1));
    final computerId = registered.single.read<String>('id');
    final twinId = registered.single.read<String?>('equipment_id');
    expect(twinId, diveComputerGearId(computerId));

    final gear = await second
        .customSelect(
          'SELECT type FROM equipment WHERE id = ?',
          variables: [Variable<String>(twinId!)],
        )
        .getSingle();
    expect(gear.read<String>('type'), 'computer');

    // The user deletes the gear item. The FK's setNull clears the link.
    await second.customStatement('DELETE FROM equipment WHERE id = ?', [
      twinId,
    ]);
    await OpenCheckStore.setRepairsOwed(second, true);
    await second.close();

    // Reopen: the device gear heal gives the computer its item back. No
    // tombstone names the deleted id, so it is re-minted at the same one.
    final third = AppDatabase(NativeDatabase(dbFile));
    addTearDown(third.close);
    final after = await third
        .customSelect('SELECT equipment_id FROM dive_computers')
        .getSingle();
    expect(after.read<String?>('equipment_id'), twinId);
  });
}
