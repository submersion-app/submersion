import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart' as db;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';

import '../../../helpers/test_database.dart';

/// A chart preset travels through every per-record sync arm unchanged
/// (issue #5504).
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
      '{"v":1,"values":{"temperature":true,"ppO2":true},'
      '"rightAxisMetric":"ppO2","rule":{"modes":["ccr"]}}';

  Map<String, dynamic> row(String id, {String name = 'Tech CCR'}) => {
    'id': id,
    'diverId': 'me',
    'name': name,
    'config': config,
    'sortOrder': 2,
    'createdAt': 1790000000000,
    'updatedAt': 1790000000000,
    'hlc': null,
  };

  test('upsert, fetch, update and delete one preset', () async {
    final s = SyncDataSerializer();

    await s.upsertRecord('chartPresets', row('p1'));
    final fetched = await s.fetchRecord('chartPresets', 'p1');
    expect(fetched!['name'], 'Tech CCR');
    expect(fetched['config'], config);
    expect(fetched['sortOrder'], 2);

    await s.upsertRecord('chartPresets', row('p1', name: 'Renamed'));
    expect((await s.fetchRecord('chartPresets', 'p1'))!['name'], 'Renamed');

    await s.deleteRecord('chartPresets', 'p1');
    expect(await s.fetchRecord('chartPresets', 'p1'), isNull);
  });

  test('batch upsert and batch fetch', () async {
    final s = SyncDataSerializer();

    await s.upsertRecords('chartPresets', [row('a'), row('b')]);
    final all = await s.fetchRecords('chartPresets', ['a', 'b']);

    expect(all.keys, unorderedEquals(['a', 'b']));
  });

  test('a full export carries the presets', () async {
    final s = SyncDataSerializer();
    await s.upsertRecords('chartPresets', [row('a'), row('b')]);

    final payload = await s.exportData(deviceId: 'device', deletions: const []);

    expect(
      payload.data.chartPresets.map((r) => r['id']),
      unorderedEquals(['a', 'b']),
    );
  });

  test('the entity is registered for the merge and the clock', () {
    expect(SyncService.entityHasUpdatedAt['chartPresets'], isTrue);
    expect(const SyncData().toJson().keys, contains('chartPresets'));
    expect(SyncRepository.hlcTargets['chartPresets'], (
      table: 'chart_presets',
      pk: 'id',
    ));
    expect(
      SyncDataSerializer().syncTableFor('chartPresets').actualTableName,
      'chart_presets',
    );
  });

  test('a payload from a build without presets reads as none', () {
    final older = const SyncData().toJson()..remove('chartPresets');

    expect(SyncData.fromJson(older).chartPresets, isEmpty);
  });
}
