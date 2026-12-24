import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';

import '../../../helpers/sync_test_devices.dart';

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
  Future<Map<String, List<String>>> rowsOn(String device) async {
    await devices.use(device);
    await devices.sync();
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

  Future<void> expectOn(Iterable<String> order, List<String> rows) async {
    for (final device in order) {
      expect(await rowsOn(device), {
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
