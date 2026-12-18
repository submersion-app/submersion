import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';

import '../../../helpers/test_database.dart';

/// Issue #5814 adds three synced tables: buddy groups (own clock), their
/// members (parent-gated children of the group) and buddy tag links
/// (parent-gated children of the buddy).
void main() {
  late AppDatabase db;
  late SyncDataSerializer serializer;

  setUp(() async {
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('d1', 'Diver', 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO dive_centers (id, name, created_at, updated_at) "
      "VALUES ('c1', 'Ocean Divers', 0, 0)",
    );
    for (final id in ['b1', 'b2']) {
      await db.customStatement(
        "INSERT INTO buddies (id, diver_id, name, created_at, updated_at) "
        "VALUES ('$id', 'd1', '$id', 0, 0)",
      );
    }
  });
  tearDown(tearDownTestDatabase);

  Map<String, dynamic> groupJson(String id, {String name = 'Staff'}) => {
    'id': id,
    'diverId': 'd1',
    'name': name,
    'diveCenterId': 'c1',
    'notes': '',
    'createdAt': 1000,
    'updatedAt': 1000,
    'hlc': null,
  };

  Map<String, dynamic> memberJson(String id, String buddyId) => {
    'id': id,
    'groupId': 'g1',
    'buddyId': buddyId,
    'createdAt': 1000,
    'hlc': null,
  };

  test('the three entities are registered everywhere they must be', () {
    expect(SyncRepository.hlcTargets['buddyGroups'], (
      table: 'buddy_groups',
      pk: 'id',
    ));
    expect(SyncRepository.hlcTargets['buddyGroupMembers'], (
      table: 'buddy_group_members',
      pk: 'id',
    ));
    expect(SyncRepository.hlcTargets['buddyTags'], (
      table: 'buddy_tags',
      pk: 'id',
    ));
    expect(
      SyncDataSerializer.parentGatedChildEntities,
      containsAll(['buddyGroupMembers', 'buddyTags']),
    );
    expect(
      SyncDataSerializer.parentGatedChildEntities,
      isNot(contains('buddyGroups')),
    );
    expect(SyncService.entityHasUpdatedAt['buddyGroups'], isTrue);
    expect(SyncService.entityHasUpdatedAt['buddyGroupMembers'], isFalse);
    expect(SyncService.entityHasUpdatedAt['buddyTags'], isFalse);
    expect(
      SyncService.parentRefs['buddyGroupMembers']!.map(
        (r) => '${r.field}->${r.parent}:${r.nullable}',
      ),
      ['groupId->buddyGroups:false', 'buddyId->buddies:false'],
    );
    expect(
      SyncDataSerializer.debugBaseTableKeys,
      containsAll(['buddyGroups', 'buddyGroupMembers', 'buddyTags']),
    );
  });

  test('a group and its members round-trip and delete', () async {
    await serializer.upsertRecord('buddyGroups', groupJson('g1'));
    final group = await serializer.fetchRecord('buddyGroups', 'g1');
    expect(group!['diveCenterId'], 'c1');
    await serializer.upsertRecords('buddyGroupMembers', [
      memberJson('m1', 'b1'),
      memberJson('m2', 'b2'),
    ]);
    expect(
      (await serializer.fetchRecords('buddyGroupMembers', ['m1', 'm2'])).keys,
      containsAll(['m1', 'm2']),
    );
    expect(
      await serializer.recordIdsFor('buddyGroupMembers'),
      containsAll(['m1', 'm2']),
    );
    await serializer.deleteRecord('buddyGroupMembers', 'm1');
    expect(await serializer.fetchRecord('buddyGroupMembers', 'm1'), isNull);
    await serializer.deleteRecord('buddyGroups', 'g1');
    expect(await serializer.fetchRecord('buddyGroups', 'g1'), isNull);
  });

  test('a second device adding the same member keeps one row', () async {
    await serializer.upsertRecord('buddyGroups', groupJson('g1'));
    await serializer.upsertRecord('buddyGroupMembers', memberJson('m1', 'b1'));
    await serializer.upsertRecord('buddyGroupMembers', memberJson('m9', 'b1'));
    await serializer.upsertRecords('buddyGroupMembers', [
      memberJson('m8', 'b1'),
    ]);
    final rows = await db
        .customSelect(
          "SELECT id FROM buddy_group_members WHERE buddy_id = 'b1'",
        )
        .get();
    expect(rows.map((r) => r.read<String>('id')), ['m1']);
  });

  test('the pair settles on the lowest id on every device', () async {
    await serializer.upsertRecord('buddyGroups', groupJson('g1'));
    await serializer.upsertRecord('buddyGroupMembers', memberJson('m5', 'b1'));
    await serializer.upsertRecord('buddyGroupMembers', memberJson('m2', 'b1'));
    var rows = await db
        .customSelect(
          "SELECT id FROM buddy_group_members WHERE buddy_id = 'b1'",
        )
        .get();
    expect(rows.map((r) => r.read<String>('id')), ['m2']);
    await serializer.upsertRecords('buddyGroupMembers', [
      memberJson('m1', 'b1'),
    ]);
    rows = await db
        .customSelect(
          "SELECT id FROM buddy_group_members WHERE buddy_id = 'b1'",
        )
        .get();
    expect(rows.map((r) => r.read<String>('id')), ['m1']);
  });

  test('a member whose group moved is exported by watermark', () async {
    await serializer.upsertRecord('buddyGroups', groupJson('g1'));
    await serializer.upsertRecord('buddyGroupMembers', memberJson('m1', 'b1'));
    await SyncRepository().markRecordPending(
      entityType: 'buddyGroups',
      recordId: 'g1',
      localUpdatedAt: 2000,
    );
    final since = await serializer.exportChangeset(
      deviceId: 'dev',
      hlcWatermark: '000000000000000:000000:0',
      deletions: const [],
    );
    expect(since.data.buddyGroups.map((r) => r['id']), contains('g1'));
    expect(since.data.buddyGroupMembers.map((r) => r['id']), contains('m1'));
  });

  test('a pending member exports without its group', () async {
    await serializer.upsertRecord('buddyGroups', groupJson('g1'));
    await serializer.upsertRecord('buddyGroupMembers', memberJson('m1', 'b1'));
    await SyncRepository().markRecordPending(
      entityType: 'buddyGroupMembers',
      recordId: 'm1',
      localUpdatedAt: 2000,
    );
    final since = await serializer.exportChangeset(
      deviceId: 'dev',
      hlcWatermark: '999999999999999:000000:0',
      deletions: const [],
    );
    expect(since.data.buddyGroupMembers.map((r) => r['id']), contains('m1'));
    expect(since.data.buddyGroups, isEmpty);
  });

  test('the changeset json carries the three lists', () {
    final data = SyncData.fromJson({
      'buddyGroups': [groupJson('g1')],
      'buddyGroupMembers': [memberJson('m1', 'b1')],
      'buddyTags': <Map<String, dynamic>>[],
    });
    final json = data.toJson();
    expect((json['buddyGroups'] as List).single['id'], 'g1');
    expect((json['buddyGroupMembers'] as List).single['id'], 'm1');
    expect(json['buddyTags'], isEmpty);
  });

  group('buddy tag links', () {
    Future<void> tag(String id, {required bool buddies}) =>
        serializer.upsertRecord('tags', {
          'id': id,
          'diverId': null,
          'name': id,
          'color': null,
          'createdAt': 2,
          'updatedAt': 2,
          'hlc': null,
          'appliesToDives': true,
          'appliesToSites': false,
          'appliesToEquipment': false,
          'appliesToMedia': false,
          'appliesToDocuments': false,
          'appliesToCenters': false,
          'appliesToBuddies': buddies,
        });

    Map<String, dynamic> link(String id, String tagId) => {
      'id': id,
      'buddyId': 'b1',
      'tagId': tagId,
      'createdAt': 3,
      'hlc': null,
    };

    test('a link to a buddy tag applies and deletes', () async {
      await tag('instructor', buddies: true);
      await serializer.upsertRecord('buddyTags', link('l1', 'instructor'));
      expect(await serializer.fetchRecord('buddyTags', 'l1'), isNotNull);
      await serializer.deleteRecord('buddyTags', 'l1');
      expect(await serializer.fetchRecord('buddyTags', 'l1'), isNull);
    });

    test('a link to a tag not offered on buddies is refused', () async {
      await tag('dive-only', buddies: false);
      await serializer.upsertRecord('buddyTags', link('l1', 'dive-only'));
      expect(await serializer.fetchRecord('buddyTags', 'l1'), isNull);
      await serializer.upsertRecords('buddyTags', [link('l2', 'dive-only')]);
      expect(await serializer.fetchRecord('buddyTags', 'l2'), isNull);
    });

    test('a link whose buddy moved is exported by watermark', () async {
      await tag('instructor', buddies: true);
      await serializer.upsertRecord('buddyTags', link('l1', 'instructor'));
      await SyncRepository().markRecordPending(
        entityType: 'buddies',
        recordId: 'b1',
        localUpdatedAt: 2000,
      );
      final since = await serializer.exportChangeset(
        deviceId: 'dev',
        hlcWatermark: '000000000000000:000000:0',
        deletions: const [],
      );
      expect(since.data.buddyTags.map((r) => r['id']), contains('l1'));
    });
  });
}
