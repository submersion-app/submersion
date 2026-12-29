import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/sync/settled_links.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';

import '../../../helpers/sync_test_devices.dart';

void main() {
  late SyncTestDevices devices;

  setUp(() async {
    devices = SyncTestDevices()..open();
    await devices.use('a');
  });

  /// The other synced tables with such a key, and why no id is dropped there
  /// that a later removal would miss.
  const otherKeys = {
    'tripSiteWishes': 'a removal names the pair as well (issue #6119)',
    'mediaOwnerLinks': 'the id is made from the pair',
    'documentOwnerLinks': 'the id is made from the pair',
    'diveCourses': 'the id is made from the pair',
    'tripCourses': 'the id is made from the pair',
    'tripDayWeather': 'the id is made from the trip and the day',
    'siteTypeDiveTypes': 'a removal is an edit of the row, not a delete',
    'viewConfigs': 'a layout is replaced, never removed by itself',
    'equipmentAttributes': 'its values are settled too (settledRowKeys)',
    'equipmentComponents': 'its values are settled too (settledRowKeys)',
  };

  test('every synced link table with an id of its own is listed, by its '
      'unique key', () async {
    final found = <String, Set<String>>{};
    for (final MapEntry(key: entity, value: target)
        in SyncRepository.hlcTargets.entries) {
      if (target.pk != 'id' || otherKeys.containsKey(entity)) continue;
      final foreign = {
        for (final key
            in await devices.db
                .customSelect('PRAGMA foreign_key_list("${target.table}")')
                .get())
          key.read<String>('from'),
      };
      for (final index
          in await devices.db
              .customSelect('PRAGMA index_list("${target.table}")')
              .get()) {
        if (index.read<int>('unique') == 0 ||
            index.read<int>('partial') == 1 ||
            index.read<String>('origin') == 'pk') {
          continue;
        }
        final columns = {
          for (final column
              in await devices.db
                  .customSelect(
                    'PRAGMA index_info("${index.read<String>('name')}")',
                  )
                  .get())
            column.read<String?>('name') ?? '(expression)',
        };
        if (columns.length > 1 && columns.any(foreign.contains)) {
          found['$entity ${(columns.toList()..sort()).join(', ')}'] = columns;
        }
      }
    }
    expect(found.keys.toSet(), {
      for (final MapEntry(key: entity, value: columns)
          in settledLinkKeys.entries)
        '$entity ${([...columns]..sort()).join(', ')}',
    });
  });

  /// The dive tags sent once a pull is over, by a serializer that knows
  /// nothing of it: the app may have stopped since. Its watermark is above
  /// every clock here but that of a row stamped since.
  Future<List<Map<String, dynamic>>> sentLinks() async {
    final serializer = SyncDataSerializer();
    await serializer.settlePullMarks();
    return (await serializer.exportChangeset(
      deviceId: 'a',
      hlcWatermark: '000000999999999:000000:a',
      deletions: const [],
    )).data.diveTags;
  }

  Map<String, dynamic> link(String id, {String tag = 'tag', int clock = 1}) => {
    'id': id,
    'diveId': 'dive',
    'tagId': tag,
    'createdAt': 1,
    'hlc': '${'$clock'.padLeft(15, '0')}:000000:peer',
  };

  group('a deletion passed on takes the row that replaced it along', () {
    setUp(() async {
      await devices.insert('dives', {'id': 'dive'});
      await devices.insert('tags', {'id': 'tag', 'applies_to_dives': 1});
    });

    test('when the two met here', () async {
      await SyncDataSerializer().upsertRecords('diveTags', [link('w1')]);
      await SyncDataSerializer().upsertRecords('diveTags', [link('w2')]);

      expect([for (final row in await sentLinks()) row['id']], ['w1']);
    });

    test('when it came after the deletion, even in a later sync', () async {
      await SyncDataSerializer().noteDeletedRow('diveTags', link('w2'));
      expect(await sentLinks(), isEmpty);
      await SyncDataSerializer().upsertRecords('diveTags', [link('w1')]);

      expect([for (final row in await sentLinks()) row['id']], ['w1']);
    });

    test('but not on a device that publishes nothing', () async {
      final serializer = SyncDataSerializer();
      await serializer.noteDeletedRow('diveTags', link('w2'));
      await serializer.settlePullMarks(keepAwaited: false);
      await serializer.upsertRecords('diveTags', [link('w1')]);

      expect(await sentLinks(), isEmpty);
    });
  });

  test('a link is not dropped for one that could not be written', () async {
    await devices.insert('dives', {'id': 'dive'});
    for (final tag in ['tag', 'tag-b']) {
      await devices.insert('tags', {
        'id': tag,
        'name': tag,
        'applies_to_dives': 1,
      });
    }
    final serializer = SyncDataSerializer();
    await serializer.upsertRecords('diveTags', [link('w1')]);

    await expectLater(
      serializer.upsertRecords('diveTags', [
        link('w1', tag: 'tag-b', clock: 2),
        {...link('w9'), 'diveId': null},
      ]),
      throwsA(anything),
    );

    expect(await devices.ids('dive_tags', {'tag_id': 'tag'}), ['w1']);
  });

  test('a link whose tag was replaced as it arrived is published when it '
      'takes the place of another', () async {
    final serializer = SyncDataSerializer();
    await devices.insert('dives', {'id': 'dive'});
    for (final (id, name) in [('tag-a', 'Wreck'), ('tag-b', 'wreck')]) {
      await serializer.upsertRecord('tags', {
        'id': id,
        'name': name,
        'createdAt': 1,
        'updatedAt': 1,
      });
    }
    await serializer.upsertRecords('diveTags', [
      for (final (id, tag) in [('w2', 'tag-a'), ('w1', 'tag-b')])
        {'id': id, 'diveId': 'dive', 'tagId': tag, 'createdAt': 1},
    ]);

    expect(await devices.ids('dive_tags', {'tag_id': 'tag-a'}), ['w1']);
    final gone = await SyncRepository().getAllDeletions();
    expect(
      [for (final d in gone) (d.entityType, d.recordId)],
      [('diveTags', 'w2')],
    );
    // Under a clock of its own, given once the pull is over.
    expect(await devices.ids('dive_tags', {'hlc': null}), isEmpty);
    expect((await sentLinks()).single['id'], 'w1');
    expect((await sentLinks()).single['hlc'], isNotNull);
  });

  test('links that meet no other leave no deletion behind', () async {
    final serializer = SyncDataSerializer();
    await devices.insert('dives', {'id': 'dive'});
    await devices.insert('tags', {'id': 'tag', 'applies_to_dives': 1});
    await serializer.upsertRecords('diveTags', [link('w1')]);
    await serializer.upsertRecord('diveTags', link('w1'));

    expect(await devices.ids('dive_tags', const {}), ['w1']);
    expect(await SyncRepository().getAllDeletions(), isEmpty);
  });
}
