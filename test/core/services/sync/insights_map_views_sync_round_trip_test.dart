import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart' as db;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';

import '../../../helpers/test_database.dart';

/// A saved map view travels through every per-record sync arm unchanged
/// (issue #6431).
void main() {
  setUp(() async {
    await setUpTestDatabase();
    final d = DatabaseService.instance.database;
    await d
        .into(d.divers)
        .insert(
          const db.DiversCompanion(
            id: Value('me'),
            name: Value('Me'),
            createdAt: Value(1),
            updatedAt: Value(1),
          ),
        );
  });
  tearDown(tearDownTestDatabase);

  const config =
      '{"v":1,"layers":["sites","grid"],"options":{"grid":{"show":"time"}},'
      '"fromANewerBuild":{"x":1}}';

  Map<String, dynamic> row(String id, {String name = 'Red Sea wrecks'}) => {
    'id': id,
    'diverId': 'me',
    'name': name,
    'config': config,
    'createdAt': 1790000000000,
    'updatedAt': 1790000000000,
    'hlc': null,
  };

  test('upsert, fetch, update and delete one view', () async {
    final s = SyncDataSerializer();

    await s.upsertRecord('insightsMapViews', row('p1'));
    final fetched = await s.fetchRecord('insightsMapViews', 'p1');
    expect(fetched!['name'], 'Red Sea wrecks');
    expect(fetched['config'], config);

    await s.upsertRecord('insightsMapViews', row('p1', name: 'Renamed'));
    expect((await s.fetchRecord('insightsMapViews', 'p1'))!['name'], 'Renamed');

    await s.deleteRecord('insightsMapViews', 'p1');
    expect(await s.fetchRecord('insightsMapViews', 'p1'), isNull);
  });

  test('batch upsert and batch fetch', () async {
    final s = SyncDataSerializer();

    await s.upsertRecords('insightsMapViews', [row('a'), row('b')]);
    final all = await s.fetchRecords('insightsMapViews', ['a', 'b']);

    expect(all.keys, unorderedEquals(['a', 'b']));
  });

  test('a full export carries the views', () async {
    final s = SyncDataSerializer();
    await s.upsertRecords('insightsMapViews', [row('a'), row('b')]);

    final payload = await s.exportData(deviceId: 'device', deletions: const []);

    expect(
      payload.data.insightsMapViews.map((r) => r['id']),
      unorderedEquals(['a', 'b']),
    );
  });

  test('the entity is registered for the merge and the clock', () {
    expect(SyncService.entityHasUpdatedAt['insightsMapViews'], isTrue);
    expect(const SyncData().toJson().keys, contains('insightsMapViews'));
    expect(SyncRepository.hlcTargets['insightsMapViews'], (
      table: 'insights_map_views',
      pk: 'id',
    ));
    expect(
      SyncDataSerializer().syncTableFor('insightsMapViews').actualTableName,
      'insights_map_views',
    );
  });

  test('a payload from a build without views reads as none', () {
    final older = const SyncData().toJson()..remove('insightsMapViews');

    expect(SyncData.fromJson(older).insightsMapViews, isEmpty);
  });

  test('the later of two edits to one view is kept, whichever arrives '
      'last', () async {
    final s = SyncDataSerializer();
    final at = DateTime.now().millisecondsSinceEpoch;
    Map<String, dynamic> edited(String name, int when) => {
      ...row('p1', name: name),
      'updatedAt': when,
      'hlc': Hlc(when, 0, 'peer').toString(),
    };
    Future<void> receive(Map<String, dynamic> view) =>
        SyncService(
          syncRepository: SyncRepository(),
          serializer: s,
        ).debugApplyPayload(
          SyncPayload(
            version: 1,
            exportedAt: 0,
            deviceId: 'peer',
            checksum: '',
            data: SyncData(insightsMapViews: [view]),
            deletions: const {},
          ),
        );
    Future<Object?> name() async =>
        (await s.fetchRecord('insightsMapViews', 'p1'))?['name'];

    await receive(edited('First', at - 2000));
    expect(await name(), 'First');
    await receive(edited('Later', at));
    expect(await name(), 'Later');
    await receive(edited('Stale', at - 1000));
    expect(await name(), 'Later');
  });
}
