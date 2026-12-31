import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';

import '../../../helpers/sync_test_devices.dart';

void main() {
  const entity = 'equipmentComponents';
  late SyncTestDevices devices;

  setUp(() async {
    devices = SyncTestDevices()..open();
    await devices.use('a');
    await devices.insert('divers', {'id': 'diver'});
    for (final gear in ['g1', 'g2', 'g3']) {
      await devices.insert('equipment', {'id': gear});
    }
  });

  Future<void> hold(String id, {String? hlc, int updatedAt = 1}) =>
      devices.insert('equipment_components', {
        'id': id,
        'parent_equipment_id': 'g1',
        'component_equipment_id': 'g2',
        'role': 'here',
        'updated_at': updatedAt,
        'hlc': ?hlc,
      });

  Future<void> receive(String id, {String? hlc, int updatedAt = 1}) =>
      SyncDataSerializer().upsertRecord(entity, {
        'id': id,
        'parentEquipmentId': 'g1',
        'componentEquipmentId': 'g2',
        'role': 'peer',
        'sortOrder': 0,
        'createdAt': 1,
        'updatedAt': updatedAt,
        'hlc': hlc,
      });

  /// The one row held, as (id, role, clock).
  Future<(String, String, String?)> held() async {
    final row = await devices.db
        .customSelect('SELECT id, role, hlc FROM equipment_components')
        .getSingle();
    return (
      row.read<String>('id'),
      row.read<String>('role'),
      row.read<String?>('hlc'),
    );
  }

  Future<List<String>> marks(String id) async => [
    for (final row
        in await devices.db
            .customSelect(
              'SELECT sync_status FROM sync_records WHERE record_id = ?',
              variables: [Variable.withString(id)],
            )
            .get())
      row.read<String>('sync_status'),
  ];

  String clock(int time) => '${'$time'.padLeft(15, '0')}:000000:peer';

  /// [id] with the values and clock a second row of the part brings.
  Future<void> settleOn(String id) async {
    await hold(id, hlc: clock(10));
    await receive('z-$id', hlc: clock(20));
  }

  test('the kept row takes the later values with their clock, and the '
      'dropped id is gone as of its own clock', () async {
    await hold('w2', hlc: clock(20));
    await SyncRepository().markRecordConflict(
      entityType: entity,
      recordId: 'w2',
      conflictDataJson: '{"_deleted": true}',
      localUpdatedAt: 1,
    );
    await receive('w1', hlc: clock(10));

    expect(await held(), ('w1', 'here', clock(20)));
    final gone = (await SyncRepository().getAllDeletions()).single;
    expect((gone.recordId, gone.originHlc), ('w2', clock(20)));
    expect(await marks('w1'), ['resend']);
    expect(await marks('w2'), isEmpty);
  });

  test('a peer copy that loses both ways changes nothing here, and the row '
      'goes out with its deletion', () async {
    await hold('w1', hlc: clock(20));
    await receive('w2', hlc: clock(10));

    expect(await held(), ('w1', 'here', clock(20)));
    expect(await marks('w1'), ['resend']);
    expect(
      (await SyncRepository().getAllDeletions()).single.originHlc,
      clock(10),
    );
  });

  test('without clocks the row updated last wins, and nothing gets a clock '
      'that an edit elsewhere would lose to', () async {
    await hold('w1', updatedAt: 5);
    await receive('w2', updatedAt: 9);

    expect(await held(), ('w1', 'peer', null));
    expect(await marks('w1'), ['resend']);
    final gone = (await SyncRepository().getAllDeletions()).single;
    expect((gone.deletedAt, gone.originHlc), (9, null));
  });

  test('the mark to send a row again is not an unpublished edit, and an edit '
      'made here since is', () async {
    await settleOn('w1');
    final repository = SyncRepository();
    expect(await repository.getPendingRecords(), isEmpty);
    expect(await repository.getPendingCount(), 0);

    await repository.markRecordPending(
      entityType: entity,
      recordId: 'w1',
      localUpdatedAt: 1,
    );
    await receive('w3', hlc: clock(30));
    expect(await marks('w1'), ['pending']);
  });

  test('a conflict the diver has to answer stays', () async {
    await hold('w1', hlc: clock(10));
    await SyncRepository().markRecordConflict(
      entityType: entity,
      recordId: 'w1',
      conflictDataJson: '{"_deleted": true}',
      localUpdatedAt: 1,
    );
    await receive('w2', hlc: clock(20));

    expect(
      (await SyncRepository().getConflictRecords()).single.conflictData,
      '{"_deleted": true}',
    );
  });

  test('a published mark is done with, an answer still open is not', () async {
    await settleOn('w1');
    await SyncDataSerializer().noteDeletedRow('diveTags', {
      'id': 'w5',
      'diveId': 'dive',
      'tagId': 'tag',
    });
    await SyncRepository().markRecordConflict(
      entityType: entity,
      recordId: 'other',
      conflictDataJson: '{}',
      localUpdatedAt: 1,
    );

    await SyncRepository().clearPendingRecords();

    expect(await marks('w1'), isEmpty);
    expect(await marks('w5'), isEmpty);
    expect(await marks('other'), ['conflict']);
  });

  test('a row that meets no other leaves no deletion behind', () async {
    await receive('w1', hlc: clock(10));
    await receive('w1', hlc: clock(20));

    expect(await held(), ('w1', 'peer', clock(20)));
    expect(await SyncRepository().getAllDeletions(), isEmpty);
    expect(await marks('w1'), isEmpty);
  });

  test('a kept row is sent even where its clock is older than what this '
      'device has sent', () async {
    final serializer = SyncDataSerializer();
    await hold('w1', hlc: clock(10));
    await receive('w2', hlc: clock(20));
    await devices.insert('equipment_attributes', {
      'id': 'w1',
      'equipment_id': 'g1',
      'attr_key': 'Serial',
      'is_custom': 1,
      'hlc': clock(10),
    });
    await serializer.upsertRecords('equipmentAttributes', [
      {
        'id': 'w2',
        'equipmentId': 'g1',
        'attrKey': 'Serial',
        'isCustom': true,
        'valueText': 'peer',
        'sortOrder': 0,
        'createdAt': 1,
        'updatedAt': 1,
        'hlc': clock(20),
      },
    ]);

    final data = (await serializer.exportChangeset(
      deviceId: 'a',
      hlcWatermark: clock(99),
      deletions: const [],
    )).data;
    expect(
      [for (final r in data.equipmentComponents) (r['id'], r['role'])],
      [('w1', 'peer')],
    );
    expect(
      [for (final r in data.equipmentAttributes) (r['id'], r['valueText'])],
      [('w1', 'peer')],
    );
  });
}
