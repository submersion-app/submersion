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
    'equipmentAttributes': 'the id of a built-in one is made from its key',
    'equipmentComponents': 'the merge does not settle two ids for a part',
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
    expect(
      await devices.ids('sync_records', {
        'record_id': 'w1',
        'sync_status': 'pending',
      }),
      hasLength(1),
    );
  });

  test('links that meet no other leave no deletion behind', () async {
    final serializer = SyncDataSerializer();
    await devices.insert('dives', {'id': 'dive'});
    await devices.insert('tags', {'id': 'tag', 'applies_to_dives': 1});
    final link = {'id': 'w1', 'diveId': 'dive', 'tagId': 'tag', 'createdAt': 1};
    await serializer.upsertRecords('diveTags', [link]);
    await serializer.upsertRecord('diveTags', link);

    expect(await devices.ids('dive_tags', const {}), ['w1']);
    expect(await SyncRepository().getAllDeletions(), isEmpty);
  });
}
