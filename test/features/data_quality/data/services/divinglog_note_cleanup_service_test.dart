import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/features/change_log/data/services/change_log_operation_undo.dart';
import 'package:submersion/features/data_quality/data/services/divinglog_note_cleanup_service.dart';

import '../../../../helpers/test_database.dart';

/// Issue #6332: the clean-up of dives imported before the import learned to
/// leave needless lines out.
void main() {
  late AppDatabase db;
  final service = DivingLogNoteCleanupService();
  final now = DateTime.utc(2026).millisecondsSinceEpoch;
  const needless =
      'Great reef.\n\nSuit: 5 mm\n\n'
      'Altitude / surface pressure: 0m ... 850m\n'
      'Gas / computer settings: Air';

  setUp(() async {
    db = await setUpTestDatabase();
    for (final id in ['a', 'b']) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion(
              id: Value(id),
              name: Value('Diver $id'),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
    }
    for (final (id, type) in [
      ('wetsuit', EquipmentType.wetsuit),
      ('fins', EquipmentType.fins),
      // The importer types gear by its name, so an accessory can be a suit.
      ('Drysuit gloves', EquipmentType.drysuit),
      ('Drysuit wrist seals', EquipmentType.drysuit),
    ]) {
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion(
              id: Value(id),
              name: Value(id),
              type: Value(type.name),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
    }
  });
  tearDown(tearDownTestDatabase);

  Future<void> seed(
    String id, {
    String notes = needless,
    String diverId = 'a',
    String? format = 'divingLogSqlite',
    String? gear,
  }) async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: Value(id),
            diverId: Value(diverId),
            notes: Value(notes),
            diveDateTime: Value(now),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: Value('s-$id'),
            diveId: Value(id),
            isPrimary: const Value(true),
            sourceFileFormat: Value(format),
            importedAt: Value(DateTime.utc(2026)),
            createdAt: Value(DateTime.utc(2026)),
          ),
        );
    if (gear != null) {
      await db
          .into(db.diveEquipment)
          .insert(
            DiveEquipmentCompanion(diveId: Value(id), equipmentId: Value(gear)),
          );
    }
  }

  Future<String> notesOf(String id) async => (await (db.select(
    db.dives,
  )..where((d) => d.id.equals(id))).getSingle()).notes;

  test(
    'finds only the diver\'s own Diving Log dives with such lines',
    () async {
      await seed('hit');
      await seed('plain', notes: 'Great reef.');
      await seed(
        'higher',
        notes: 'Altitude / surface pressure: 850m ... 1700m',
      );
      await seed('other-diver', diverId: 'b');
      await seed('csv', format: 'csv');
      await seed('typed', format: null);
      // Nothing shows that the import wrote this line.
      await seed('suit-alone', notes: 'Suit: leaks', gear: 'wetsuit');

      expect(await service.affectedDives(diverId: 'a'), ['hit']);
      expect(
        await service.affectedDives(diverId: 'a', scopeDiveIds: {'hit', 'csv'}),
        ['hit'],
      );
    },
  );

  test('a gas name stays unless a cylinder has that gas', () async {
    for (final (id, gas, o2, he) in [
      ('air', 'Nitrox', 21.0, 0.0),
      ('measured-air', 'Nitrox', 20.9, 0.0),
      ('unset', 'Nitrox', 0.0, 0.0),
      ('ean', 'Nitrox', 32.0, 0.0),
      ('stage-only', 'Trimix', 50.0, 0.0),
      ('tx', 'Trimix', 18.0, 45.0),
    ]) {
      await seed(id, notes: 'Gas / computer settings: $gas');
      await db
          .into(db.diveTanks)
          .insert(
            DiveTanksCompanion(
              id: Value('t-$id'),
              diveId: Value(id),
              o2Percent: Value(o2),
              hePercent: Value(he),
            ),
          );
    }
    expect(
      await service.affectedDives(diverId: 'a'),
      unorderedEquals(['ean', 'tx']),
    );
  });

  for (final part in ['Drysuit gloves', 'Drysuit wrist seals']) {
    test('"$part" does not stand in for the suit', () async {
      await seed('part', gear: part);
      await service.clean(['part']);
      expect(await notesOf('part'), 'Great reef.\n\nSuit: 5 mm');
    });
  }

  test('keeps the same line inside the diver\'s own text', () async {
    const own = 'Nice.\n\nGas / computer settings: Air\n\nWarm.';
    await seed(
      'own',
      notes: '$own\n\nAltitude / surface pressure: 0m ... 850m',
    );
    await service.clean(['own']);
    expect(await notesOf('own'), own);
    expect(await service.affectedDives(diverId: 'a'), isEmpty);
  });

  test('a cleaned dive is not offered again', () async {
    await seed(
      'one',
      notes:
          'Suit: too warm\n\nCurrent: strong\n\nSuit: 5 mm\n\n'
          'Gas / computer settings: Air',
      gear: 'wetsuit',
    );
    await service.clean(['one']);
    expect(await notesOf('one'), 'Suit: too warm\n\nCurrent: strong');
    expect(await service.affectedDives(diverId: 'a'), isEmpty);
  });

  test('ticks when the notes change', () async {
    await seed('one');
    final tick = expectLater(service.watchChanges(), emits(null));
    await service.clean(['one']);
    await tick;
  });

  test('cleans in one change log operation, which undoes the whole '
      'run', () async {
    await seed('no-suit');
    await seed('suit', gear: 'wetsuit');
    final progress = <(int, int)>[];

    final result = await service.clean([
      'no-suit',
      'suit',
    ], onProgress: (done, total) => progress.add((done, total)));

    expect(await notesOf('no-suit'), 'Great reef.\n\nSuit: 5 mm');
    expect(await notesOf('suit'), 'Great reef.');
    expect(result.diveIds, unorderedEquals(['no-suit', 'suit']));
    expect(result.failed, 0);
    expect(progress.last, (2, 2));
    final operation = (await db.select(db.changeLogOperations).get())
        .singleWhere((o) => o.label == ChangeLogLabels.cleanImportNotes);
    expect(operation.id, result.operationId);

    expect(
      await undoChangeLogOperation(
        result.operationId,
        includeChangedSince: false,
      ),
      isTrue,
    );
    expect(await notesOf('no-suit'), needless);
    expect(await notesOf('suit'), needless);
  });

  test('undo keeps notes edited after the clean-up', () async {
    await seed('one');
    final result = await service.clean(['one']);
    await (db.update(db.dives)..where((d) => d.id.equals('one'))).write(
      const DivesCompanion(notes: Value('Rewritten')),
    );
    await undoChangeLogOperation(
      result.operationId,
      includeChangedSince: false,
    );
    expect(await notesOf('one'), 'Rewritten');
  });

  test('a dive whose lines are gone by then is left alone', () async {
    await seed('one', notes: 'Great reef.');
    final result = await service.clean(['one']);
    expect(result.diveIds, isEmpty);
    expect(result.operationId, isNull);
    expect(await notesOf('one'), 'Great reef.');
  });

  test('a log larger than one chunk is cleaned completely', () async {
    final ids = [for (var i = 0; i < 230; i++) 'd$i'];
    for (final id in ids) {
      await seed(id);
    }
    final result = await service.clean(ids);
    expect(result.diveIds, hasLength(230));
    expect(await service.affectedDives(diverId: 'a'), isEmpty);
  });
}
