import 'dart:async';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/database_repair/repair_debt.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';

import '../../../helpers/sync_test_devices.dart';

/// As on a full disk.
class _NoMarks extends SyncDataSerializer {
  @override
  Future<void> settlePullMarks({bool keepAwaited = true}) =>
      throw StateError('disk full');
}

/// The same gear part, or the same custom attribute, added to one item on
/// two devices before they meet (issue #6125). Both kinds go through each
/// sync together.
void main() {
  late SyncTestDevices devices;

  setUp(() => devices = SyncTestDevices()..open());

  /// By entity: the table, what makes two rows the same, and the column a
  /// diver edits.
  const kinds = {
    'equipmentComponents': (
      table: 'equipment_components',
      key: {'parent_equipment_id': 'g1', 'component_equipment_id': 'g2'},
      value: 'role',
    ),
    'equipmentAttributes': (
      table: 'equipment_attributes',
      key: {'equipment_id': 'g1', 'attr_key': 'Serial', 'is_custom': 1},
      value: 'value_text',
    ),
  };

  /// What the rows belong to. In a [big] library a sync sends only what
  /// changed; in a small one the whole library is written again, and a row
  /// removed or dropped by then is in no file of this device any more.
  Future<void> haveGear({bool big = true}) async {
    await devices.insert('divers', {'id': 'diver'});
    for (final gear in ['g1', 'g2', 'g3']) {
      await devices.insert('equipment', {'id': gear});
    }
    for (var i = 0; big && i < 200; i++) {
      await devices.insert('buddies', {'id': 'buddy-$i'});
    }
  }

  Future<void> mark(String entity, String id) =>
      SyncRepository().markRecordPending(
        entityType: entity,
        recordId: id,
        localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
      );

  Future<void> add(String id, String value) async {
    for (final MapEntry(key: entity, value: kind) in kinds.entries) {
      await devices.insert(kind.table, {
        'id': id,
        ...kind.key,
        kind.value: value,
      });
      await mark(entity, id);
    }
  }

  /// Edits every row the device at hand holds, whatever its id is now.
  Future<void> edit(String value) async {
    for (final MapEntry(key: entity, value: kind) in kinds.entries) {
      for (final id in await devices.ids(kind.table, kind.key)) {
        await devices.db.customStatement(
          'UPDATE ${kind.table} SET ${kind.value} = ?, updated_at = ? '
          'WHERE id = ?',
          [value, DateTime.now().millisecondsSinceEpoch, id],
        );
        await mark(entity, id);
      }
    }
  }

  Future<void> remove() async {
    for (final MapEntry(key: entity, value: kind) in kinds.entries) {
      for (final id in await devices.ids(kind.table, kind.key)) {
        await devices.db.customStatement(
          'DELETE FROM ${kind.table} WHERE id = ?',
          [id],
        );
        await SyncRepository().logDeletion(entityType: entity, recordId: id);
      }
    }
  }

  /// Syncs [device] and answers its rows as "id value", by table.
  Future<Map<String, List<String>>> rowsOn(
    String device, {
    Set<String> unseen = const {},
  }) async {
    await devices.use(device);
    await devices.sync(unseen: unseen);
    return {
      for (final kind in kinds.values)
        kind.table: [
          for (final row
              in await devices.db
                  .customSelect(
                    'SELECT id, ${kind.value} AS v FROM ${kind.table} '
                    'ORDER BY id',
                  )
                  .get())
            '${row.read<String>('id')} ${row.read<String>('v')}',
        ],
    };
  }

  Future<void> expectOn(
    Iterable<String> order,
    List<String> rows, {
    Set<String> unseen = const {},
  }) async {
    for (final device in order) {
      expect(await rowsOn(device, unseen: unseen), {
        for (final kind in kinds.values) kind.table: rows,
      }, reason: device);
    }
  }

  /// Device b adds and publishes, then device a adds, later.
  Future<void> bothAdd({
    required String bId,
    required String aId,
    bool big = true,
  }) async {
    await devices.use('b');
    await haveGear(big: big);
    await add(bId, 'from b');
    await devices.sync();
    await devices.use('a');
    await haveGear(big: big);
    await add(aId, 'from a');
  }

  for (final (bId, aId) in [('w2', 'w1'), ('w1', 'w2')]) {
    test('one row stays everywhere, with the values saved last '
        '($bId, then $aId)', () async {
      await bothAdd(bId: bId, aId: aId);
      await expectOn(['a', 'b', 'c', 'a', 'b'], ['w1 from a']);
    });

    test('a removal stays on a new device ($bId, then $aId)', () async {
      await bothAdd(bId: bId, aId: aId, big: false);
      await devices.sync();
      await remove();
      await expectOn(['a', 'c', 'b', 'a'], []);
    });

    test('an edit made before the devices met wins on every device '
        '($bId, then $aId)', () async {
      await bothAdd(bId: bId, aId: aId);
      // Saved after a's row, and not sent before a settles the two.
      await devices.use('b');
      await edit('edited on b');
      await expectOn(['a'], ['w1 from a']);
      await expectOn(['b', 'c', 'a', 'b', 'c'], ['w1 edited on b']);
    });

    test('an edit of the row a sender still held is not lost '
        '($bId, then $aId)', () async {
      await bothAdd(bId: bId, aId: aId);
      await devices.use('b');
      await edit('edited on b');
      await devices.sync();
      await expectOn(['a', 'c', 'b', 'a'], ['w1 edited on b']);
    });
  }

  test('a removal read in the same sync as the row it is about is not '
      'missed', () async {
    // Device a adds, device b adds later, and neither has read the other.
    await bothAdd(bId: 'w1', aId: 'w2');
    await devices.sync(unseen: {'b'});
    // Device b settles on w1 with the values of device a, then removes it.
    await expectOn(['b'], ['w1 from a']);
    await remove();
    await expectOn(['b', 'a', 'c', 'b', 'a'], []);
  });

  test('a removal is not missed after an upload that failed', () async {
    await bothAdd(bId: 'w1', aId: 'w2');
    await devices.sync(unseen: {'b'});
    // Device a settles the two and cannot publish it.
    await devices.syncWithFailedUpload();
    await devices.use('b');
    await remove();
    await devices.sync(unseen: {'a'});
    await expectOn(['a', 'b', 'c', 'a'], []);
  });

  test('a removal stays on a new device after the row was edited under its '
      'dropped id', () async {
    await bothAdd(bId: 'w2', aId: 'w1');
    await devices.sync();
    await devices.use('b');
    await edit('edited on b');
    await devices.sync(unseen: {'a'});
    await expectOn(['a'], ['w1 edited on b']);
    await remove();
    await devices.sync();
    // Device a logged "w2 deleted" twice, the second time after the edit.
    // Device c reads both before the edit itself.
    await expectOn(['c'], [], unseen: {'b'});
    await expectOn(['c', 'b', 'a'], []);
  });

  test('an edit already published under the dropped id raises no '
      'conflict', () async {
    await bothAdd(bId: 'w2', aId: 'w1');
    await devices.sync();
    await devices.use('b');
    await edit('edited on b');
    await devices.sync(unseen: {'a'});
    // Reads "w2 deleted", older than its edit, and then w1.
    await expectOn(['b', 'a', 'b', 'c'], ['w1 edited on b']);
  });

  test('a sync that cannot mark the rows to send leaves no repair '
      'waiting', () async {
    await bothAdd(bId: 'w1', aId: 'w2');
    await devices.sync(serializer: _NoMarks());

    final debt = RepairDebt.open(devices.db);
    addTearDown(() => debt.close(repaired: false));
    var waited = false;
    unawaited(debt.runAlone(() async {}, onWait: () => waited = true));
    await pumpEventQueue();
    expect(waited, isFalse);
  });

  test('an edit is not lost to a row that never had a clock', () async {
    await devices.use('b');
    await haveGear();
    // From before these rows had clocks, so nothing marks it for sync.
    for (final kind in kinds.values) {
      await devices.insert(kind.table, {
        'id': 'w2',
        ...kind.key,
        kind.value: 'old on b',
      });
    }
    await devices.sync();
    await devices.use('a');
    await haveGear();
    for (final kind in kinds.values) {
      await devices.insert(kind.table, {
        'id': 'w1',
        ...kind.key,
        kind.value: 'old on a',
      });
    }
    await devices.use('b');
    await edit('edited on b');
    await expectOn(['a'], ['w1 old on a']);
    await expectOn(['b', 'a', 'c'], ['w1 edited on b']);
  });

  group('a device that cannot read the file of the row that stays '
      'has it from another', () {
    // Device c adds w2 and never reads device b, which adds w1. The files of
    // the one that joins first are read first; the one that adds last has
    // the values that stay. Device a passes on by itself only what is newer
    // than all it has published, so it publishes something else after both.
    for (final (name, joins, adds, stays) in [
      ('they meet on a, b saved last', ['b', 'c'], ['c', 'b'], 'from b'),
      ('they meet on a, c saved last', ['b', 'c'], ['b', 'c'], 'from c'),
      ('they met on b, read last', ['c', 'b'], ['c', 'c-sync', 'b'], 'from b'),
      ('they met on b, read first', ['b', 'c'], ['c', 'c-sync', 'b'], 'from b'),
    ]) {
      test(name, () async {
        Future<void> syncOf(String device, {Set<String> unseen = const {}}) =>
            devices.sync(unseen: {...unseen, if (device == 'c') 'b'});
        await devices.use('a');
        await haveGear();
        await devices.sync();
        for (final device in joins) {
          await devices.use(device);
          await syncOf(device);
        }
        for (final step in adds) {
          final device = step[0];
          await devices.use(device);
          if (step == device) {
            await add(device == 'b' ? 'w1' : 'w2', 'from $device');
          } else {
            await syncOf(device);
          }
        }
        await devices.use('a');
        await devices.insert('buddies', {'id': 'later'});
        await mark('buddies', 'later');
        await syncOf('a', unseen: {'b', 'c'});
        // Those that have not published yet do so now, b before c reads a.
        await devices.use('b');
        await syncOf('b', unseen: {if (!adds.contains('c-sync')) 'c'});
        if (!adds.contains('c-sync')) {
          await devices.use('c');
          await syncOf('c');
        }
        await expectOn(['a'], ['w1 $stays']);
        await expectOn(['c'], ['w1 $stays'], unseen: {'b'});
      });
    }
  });

  test('two parts that swap places are still two parts', () async {
    Future<Map<String, String>> parts(String device) async {
      await devices.use(device);
      await devices.sync();
      return {
        for (final row
            in await devices.db
                .customSelect(
                  'SELECT id, component_equipment_id AS part '
                  'FROM equipment_components',
                )
                .get())
          row.read<String>('id'): row.read<String>('part'),
      };
    }

    await devices.use('a');
    await haveGear();
    for (final (id, part) in [('w1', 'g2'), ('w2', 'g3')]) {
      await devices.insert('equipment_components', {
        'id': id,
        'parent_equipment_id': 'g1',
        'component_equipment_id': part,
      });
      await mark('equipmentComponents', id);
    }
    await devices.sync();
    expect(await parts('b'), {'w1': 'g2', 'w2': 'g3'});

    await devices.use('a');
    for (final (id, part) in [('w1', 'g1'), ('w2', 'g2'), ('w1', 'g3')]) {
      await devices.db.customUpdate(
        'UPDATE equipment_components SET component_equipment_id = ? '
        'WHERE id = ?',
        variables: [Variable.withString(part), Variable.withString(id)],
      );
      await mark('equipmentComponents', id);
    }
    await devices.sync();
    for (final device in ['b', 'c', 'a']) {
      expect(await parts(device), {'w1': 'g3', 'w2': 'g2'}, reason: device);
    }
  });
}
