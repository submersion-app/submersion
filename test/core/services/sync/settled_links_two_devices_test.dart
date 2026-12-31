import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/tag_scope_tables.dart';
import 'package:submersion/core/services/sync/settled_links.dart';

import '../../../helpers/sync_test_devices.dart';

/// The same link made on two devices before they meet, for every table that
/// keeps one of the two ids. All tables go through each sync together.
void main() {
  late SyncTestDevices devices;

  setUp(() => devices = SyncTestDevices()..open());

  /// The row every link of a kind points at, by the column that names it.
  const targets = {
    'diver_id': ('divers', 'diver'),
    'dive_id': ('dives', 'dive'),
    'tag_id': ('tags', 'tag'),
    'dive_type_id': ('dive_types', 'my-type'),
    'site_id': ('dive_sites', 'site'),
    'site_type_id': ('site_types', 'my-site-type'),
    'equipment_id': ('equipment', 'gear'),
    'media_id': ('media', 'photo'),
    'document_id': ('documents', 'document'),
    'dive_center_id': ('dive_centers', 'center'),
    'buddy_id': ('buddies', 'buddy'),
    'group_id': ('buddy_groups', 'group'),
    'role_id': ('dive_roles', 'my-role'),
    'trip_id': ('trips', 'trip'),
    'set_id': ('equipment_sets', 'set'),
    'included_set_id': ('equipment_sets', 'other-set'),
    'preset_id': ('weight_presets', 'preset'),
    'config_id': ('cylinder_configs', 'config'),
  };

  final tables = {
    for (final entity in settledLinkKeys.keys)
      entity: SyncRepository.hlcTargets[entity]!.table,
  };

  Map<String, Object?> pairOf(String entity) => {
    for (final column in settledLinkKeys[entity]!) column: targets[column]!.$2,
  };

  /// What the links point at, which both devices already have.
  Future<void> haveTargets() async {
    for (final (table, id) in targets.values.toSet()) {
      await devices.insert(table, {
        'id': id,
        if (table == 'tags') ...{
          for (final scope in [
            'dives',
            'sites',
            'equipment',
            'media',
            'documents',
            'centers',
            'buddies',
          ])
            'applies_to_$scope': 1,
        },
        if (table == 'equipment_sets' ||
            table == 'dive_types' ||
            table == 'site_types' ||
            table == 'dive_roles')
          'name': id,
      });
    }
  }

  /// Links every pair under [id]. A link the app makes is [marked] for sync
  /// and gets a clock; one an old migration seeded is not and has none.
  Future<void> link(String id, {bool marked = true}) async {
    for (final MapEntry(key: entity, value: table) in tables.entries) {
      await devices.insert(table, {'id': id, ...pairOf(entity)});
      if (!marked) continue;
      await SyncRepository().markRecordPending(
        entityType: entity,
        recordId: id,
        localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
      );
    }
  }

  /// Removes every pair as the app does: by the id its row has now.
  Future<void> unlink() async {
    for (final MapEntry(key: entity, value: table) in tables.entries) {
      for (final id in await devices.ids(table, pairOf(entity))) {
        await devices.db.customStatement('DELETE FROM "$table" WHERE id = ?', [
          id,
        ]);
        await SyncRepository().logDeletion(entityType: entity, recordId: id);
      }
    }
  }

  /// Syncs [device] and answers the ids it holds, by entity; the entities
  /// holding [expected] are left out, so a failure names only the others.
  Future<Map<String, List<String>>> otherThan(
    List<String> expected,
    String device, {
    Set<String> unseen = const {},
  }) async {
    await devices.use(device);
    await devices.sync(unseen: unseen);
    return {
      for (final MapEntry(key: entity, value: table) in tables.entries)
        if (await devices.ids(table, pairOf(entity)) case final held
            when held.join() != expected.join())
          entity: held,
    };
  }

  /// Device b links and publishes, then device a does so and is at hand.
  Future<void> bothLink({required String bId, required String aId}) async {
    await devices.use('b');
    await haveTargets();
    await link(bId);
    await devices.sync();
    await devices.use('a');
    await haveTargets();
    await link(aId);
    expect(await otherThan(['w1'], 'a'), isEmpty);
  }

  for (final (bId, aId) in [('w2', 'w1'), ('w1', 'w2')]) {
    test('a link removed after they met stays off a new device '
        '($bId, then $aId)', () async {
      await bothLink(bId: bId, aId: aId);
      await unlink();
      await devices.sync();
      expect(await otherThan([], 'c'), isEmpty);
      expect(await otherThan([], 'b'), isEmpty);
      expect(await otherThan([], 'a'), isEmpty);
    });
  }

  test('the link itself stays, under one id everywhere', () async {
    await bothLink(bId: 'w2', aId: 'w1');
    for (final device in ['b', 'c', 'a', 'b']) {
      expect(await otherThan(['w1'], device), isEmpty, reason: device);
    }
  });

  /// Device a has published before, so only what is marked goes out next.
  /// The other rows keep that small beside the base, which would otherwise
  /// be written again, whole.
  Future<void> publishTargets() async {
    await devices.use('a');
    await haveTargets();
    for (var i = 0; i < 300; i++) {
      await devices.insert('buddies', {'id': 'other-$i'});
    }
    await devices.sync();
  }

  test('a link only an old migration made here replaces a published one '
      'on every device', () async {
    await publishTargets();
    await devices.use('b');
    await devices.sync();
    await link('w2');
    await devices.sync();
    await devices.use('a');
    await link('w1', marked: false);
    for (final device in ['a', 'b', 'c', 'a']) {
      expect(await otherThan(['w1'], device), isEmpty, reason: device);
    }
  });

  test('a link made again is on every device until it is removed '
      'again', () async {
    await bothLink(bId: 'w2', aId: 'w1');
    await unlink();
    await devices.sync();
    expect(await otherThan([], 'c'), isEmpty);
    expect(await otherThan([], 'b'), isEmpty);
    await devices.use('a');
    await link('w3');
    await devices.sync();
    for (final device in ['d', 'c', 'b']) {
      expect(await otherThan(['w3'], device), isEmpty, reason: device);
    }
    await unlink();
    await devices.sync();
    for (final device in ['c', 'a', 'd', 'e']) {
      expect(await otherThan([], device), isEmpty, reason: device);
    }
  });

  test('a link not yet published ends the same on every device after a '
      'removal elsewhere', () async {
    await devices.use('b');
    await haveTargets();
    await link('w2');
    await devices.use('a');
    await haveTargets();
    await link('w1');
    await devices.sync();
    await unlink();
    await devices.sync();
    // Made apart from the one removed, so it stands.
    for (final device in ['b', 'a', 'c']) {
      expect(await otherThan(['w2'], device), isEmpty, reason: device);
    }
  });

  group('a device that cannot read the file of the link that stays '
      'has it from another', () {
    // Device c links under w2 and never reads device b, which links under w1.
    // The files of the one that joins first are read first.
    for (final (name, joins, links) in [
      ('they meet on a', ['b', 'c'], ['b', 'c']),
      ('they met on b, which is read first', ['b', 'c'], ['c', 'b']),
      ('they met on b, which is read last', ['c', 'b'], ['c', 'b']),
    ]) {
      test(name, () async {
        await publishTargets();
        Future<void> syncOf(String device) =>
            devices.sync(unseen: {if (device == 'c') 'b'});
        for (final device in joins) {
          await devices.use(device);
          await syncOf(device);
        }
        for (final device in links) {
          await devices.use(device);
          await link(device == 'b' ? 'w1' : 'w2');
          await syncOf(device);
        }
        expect(await otherThan(['w1'], 'a'), isEmpty);
        expect(await otherThan(['w1'], 'c', unseen: {'b'}), isEmpty);
      });
    }
  });

  test('a removal is not missed after an upload that failed', () async {
    await devices.use('b');
    await haveTargets();
    await link('w1');
    await devices.sync();
    await devices.use('a');
    await haveTargets();
    await devices.sync(unseen: {'b'});
    await link('w2');
    // Device a settles the two and cannot publish it.
    await devices.syncWithFailedUpload();
    await devices.use('b');
    await unlink();
    await devices.sync();
    for (final device in ['a', 'b', 'c', 'a']) {
      expect(await otherThan([], device), isEmpty, reason: device);
    }
  });

  test('a link made again after the older one was removed stays', () async {
    await publishTargets();
    await devices.use('b');
    await devices.sync();
    await link('w1');
    await devices.sync();
    await unlink();
    await devices.sync();
    // Device a has read neither; it reads the older link, then its removal.
    await devices.use('a');
    await link('w2');
    for (final device in ['a', 'b', 'c', 'a']) {
      expect(await otherThan(['w1'], device), isEmpty, reason: device);
    }
  });

  test('a link without a clock from another device stays removable', () async {
    await publishTargets();
    await devices.use('b');
    await haveTargets();
    await link('w1', marked: false);
    await devices.sync();
    await devices.use('c');
    await devices.sync();
    await devices.use('d');
    await haveTargets();
    await link('w2', marked: false);
    await devices.sync(unseen: {'a', 'b', 'c'});
    await devices.use('b');
    await unlink();
    await devices.sync(unseen: {'d'});
    // Device c settles the two before it reads the removal.
    expect(await otherThan(['w1'], 'c', unseen: {'b'}), isEmpty);
    expect(await otherThan([], 'c'), isEmpty);
  });

  test('a link that settling drops leaves no conflict to resolve', () async {
    await publishTargets();
    await devices.use('b');
    await haveTargets();
    await link('w1', marked: false);
    await devices.sync();
    await devices.use('c');
    await haveTargets();
    await devices.sync(unseen: {'b'});
    for (final MapEntry(key: entity, value: table) in tables.entries) {
      await devices.insert(table, {
        'id': 'w2',
        ...pairOf(entity),
        'created_at': DateTime.now().millisecondsSinceEpoch + 60000,
      });
      await SyncRepository().markRecordConflict(
        entityType: entity,
        recordId: 'w2',
        conflictDataJson: '{"_deleted": true}',
        localUpdatedAt: 1,
      );
    }
    // The sync itself expects to find no conflict.
    expect(await otherThan(['w1'], 'c'), isEmpty);
    expect(await SyncRepository().getConflictRecords(), isEmpty);
  });

  group('a packed item keeps the bag of the copy that gave way', () {
    Future<void> pack(String id, {String? bag}) async {
      await devices.insert('trip_equipment', {
        'id': id,
        ...pairOf('tripEquipment'),
        'bag_equipment_id': bag,
        if (bag != null) 'bag_hlc': await SyncRepository().issueRowClock(),
      });
      await SyncRepository().markRecordPending(
        entityType: 'tripEquipment',
        recordId: id,
        localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
      );
    }

    /// Puts the packed item in the bag, as the trip page does.
    Future<void> putInBag(String id) async {
      final clock = await SyncRepository().issueRowClock();
      await devices.db.customStatement(
        "UPDATE trip_equipment SET bag_equipment_id = 'bag', bag_hlc = ?, "
        'hlc = ? WHERE id = ?',
        [clock, clock, id],
      );
      await SyncRepository().markRecordPending(
        entityType: 'tripEquipment',
        recordId: id,
        localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
        stampClock: false,
      );
    }

    Future<void> expectInBag(List<String> order) async {
      for (final device in order) {
        await devices.use(device);
        await devices.sync();
        expect(
          await devices.ids('trip_equipment', {'bag_equipment_id': 'bag'}),
          ['w1'],
          reason: device,
        );
      }
    }

    setUp(() async {
      await devices.use('a');
      await devices.insert('equipment', {'id': 'bag'});
      await publishTargets();
      await devices.use('b');
      await devices.sync();
    });

    test('when both publish before either reads the other', () async {
      await pack('w2', bag: 'bag');
      await devices.sync();
      await devices.use('a');
      await pack('w1');
      await devices.sync(unseen: {'b'});
      await expectInBag(['a', 'b', 'c', 'a', 'b']);
    });

    test('when it is put in the bag in a later sync', () async {
      await pack('w2');
      await devices.sync();
      await putInBag('w2');
      await devices.sync();
      await devices.use('a');
      await pack('w1');
      await expectInBag(['a', 'b', 'a', 'c']);
    });

    test('when it is put in the bag after the other device settled', () async {
      await pack('w2');
      await devices.sync();
      await devices.use('a');
      await pack('w1');
      await devices.sync();
      await devices.use('b');
      await putInBag('w2');
      await devices.sync(unseen: {'a'});
      await expectInBag(['b', 'a', 'b', 'c']);
    });

    test('when the row that stays was packed again elsewhere since', () async {
      await pack('w1');
      await devices.sync();
      await devices.use('c');
      await haveTargets();
      await devices.sync(unseen: {'b'});
      await devices.use('b');
      await putInBag('w1');
      await devices.sync();
      // Later than the bag, so that the row that stays is the newer one.
      await devices.use('c');
      await pack('w2');
      await devices.sync(unseen: {'b'});
      await expectInBag(['a', 'c', 'b', 'd', 'a']);
    });
  });

  group('two tags of one name become one tag', () {
    /// Makes tag [id], under a name of its own.
    Future<void> makeTag(String id) => devices.insert('tags', {
      'id': id,
      'name': id,
      for (final scope in tagScopeTables) scope.scopeColumn: 1,
    });

    /// Links the item of every tag table to [tagId] under [id].
    Future<void> tagAll(String tagId, String id) async {
      for (final scope in tagScopeTables) {
        await devices.insert(scope.junctionTable, {
          'id': id,
          scope.parentColumn: targets[scope.parentColumn]!.$2,
          'tag_id': tagId,
        });
        await SyncRepository().markRecordPending(
          entityType: scope.syncEntity,
          recordId: id,
          localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
        );
      }
    }

    /// Syncs [device] and answers its links, by table, other than [expected],
    /// which names the tag each link id is on.
    Future<Map<String, List<String>>> tagLinksOtherThan(
      Map<String, String> expected,
      String device,
    ) async {
      await devices.use(device);
      await devices.sync();
      return {
        for (final scope in tagScopeTables)
          if ([
                for (final tag in ['tag-a', 'tag-b'])
                  for (final id in await devices.ids(scope.junctionTable, {
                    'tag_id': tag,
                  }))
                    '$id on $tag',
              ]
              case final held
              when !setEquals(held.toSet(), {
                for (final MapEntry(key: id, value: tag) in expected.entries)
                  '$id on $tag',
              }))
            scope.junctionTable: held,
      };
    }

    Future<void> nameTag(String id, String name) async {
      await devices.db.customStatement(
        'UPDATE tags SET name = ? WHERE id = ?',
        [name, id],
      );
      await SyncRepository().markRecordPending(
        entityType: 'tags',
        recordId: id,
        localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
      );
    }

    /// Device b names tag-a and device a names tag-b, so that the two names
    /// meet at a sync: on both devices, or on a alone when b [publishes]
    /// first. Device a then no longer has tag-b to publish.
    Future<void> nameAlike({required bool publishes}) async {
      await devices.use('b');
      await nameTag('tag-a', 'Wreck');
      if (publishes) await devices.sync();
      await devices.use('a');
      await nameTag('tag-b', 'wreck');
      await devices.sync();
    }

    /// Takes link w1 off the item of every tag table on device c, which
    /// reads it from device b and has never met the other tag.
    Future<void> takeOffOnC() async {
      await devices.use('c');
      await devices.sync(unseen: {'a', 'd'});
      for (final scope in tagScopeTables) {
        expect(await devices.ids(scope.junctionTable, const {}), ['w1']);
        await devices.db.customStatement('DELETE FROM ${scope.junctionTable}');
        await SyncRepository().logDeletion(
          entityType: scope.syncEntity,
          recordId: 'w1',
        );
      }
      await devices.sync(unseen: {'a', 'd'});
    }

    // In both, device a reads the two tags of one name before the removal.
    test('a link taken off stays off where its tag is replaced as it '
        'arrives', () async {
      await devices.use('b');
      await haveTargets();
      await makeTag('tag-b');
      await tagAll('tag-b', 'w1');
      await devices.sync();
      // Both links are older than the removal; one made since would stay.
      await devices.use('a');
      await haveTargets();
      await makeTag('tag-a');
      await nameTag('tag-a', 'tag-B');
      await tagAll('tag-a', 'w2');
      await takeOffOnC();
      for (final device in ['a', 'b', 'c', 'a']) {
        expect(await tagLinksOtherThan({}, device), isEmpty, reason: device);
      }
    });

    test('a link taken off stays off where its tag is replaced after it '
        'arrived', () async {
      await devices.use('b');
      await haveTargets();
      await makeTag('tag-b');
      await tagAll('tag-b', 'w1');
      await devices.sync();
      expect(await tagLinksOtherThan({'w1': 'tag-b'}, 'a'), isEmpty);
      await devices.use('d');
      await haveTargets();
      await makeTag('tag-a');
      await nameTag('tag-a', 'tag-B');
      await devices.sync(unseen: {'a', 'b'});
      await takeOffOnC();
      for (final device in ['a', 'b', 'c', 'd', 'a']) {
        expect(await tagLinksOtherThan({}, device), isEmpty, reason: device);
      }
    });

    for (final publishes in [false, true]) {
      final meet = publishes ? 'on one device' : 'on both devices';

      // The tag that stays is tag-a; its link has the lower or the higher id.
      for (final (linkA, linkB) in [('w1', 'w2'), ('w2', 'w1')]) {
        test('an item that carried both keeps one link '
            '($linkA on the tag that stays, they meet $meet)', () async {
          await devices.use('a');
          await haveTargets();
          await makeTag('tag-a');
          await makeTag('tag-b');
          await tagAll('tag-a', linkA);
          await tagAll('tag-b', linkB);
          await devices.sync();
          expect(
            await tagLinksOtherThan({linkA: 'tag-a', linkB: 'tag-b'}, 'b'),
            isEmpty,
          );
          await nameAlike(publishes: publishes);
          for (final device in ['b', 'a', 'c', 'b', 'a']) {
            expect(
              await tagLinksOtherThan({'w1': 'tag-a'}, device),
              isEmpty,
              reason: device,
            );
          }
        });
      }

      test('an item that carried the tag that goes carries the other '
          '(they meet $meet)', () async {
        await devices.use('a');
        await haveTargets();
        await makeTag('tag-a');
        await makeTag('tag-b');
        await tagAll('tag-b', 'w1');
        await devices.sync();
        expect(await tagLinksOtherThan({'w1': 'tag-b'}, 'b'), isEmpty);
        await nameAlike(publishes: publishes);
        for (final device in ['b', 'a', 'c']) {
          expect(
            await tagLinksOtherThan({'w1': 'tag-a'}, device),
            isEmpty,
            reason: device,
          );
        }
      });
    }
  });
}
