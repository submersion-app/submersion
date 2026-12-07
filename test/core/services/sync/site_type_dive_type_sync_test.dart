import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';

import '../../../helpers/test_database.dart';

/// The site type to dive type mapping syncs as `siteTypeDiveTypes` (v422,
/// issue #2026).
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
    await db
        .into(db.siteTypeDiveTypes)
        .insert(
          SiteTypeDiveTypesCompanion.insert(
            id: 'm-5',
            diverId: 'd1',
            siteTypeId: 'quarry',
            diveTypeId: 'training',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  Future<List<SiteTypeDiveTypeRow>> rows() =>
      db.select(db.siteTypeDiveTypes).get();

  test('export, fetch, upsert, and delete round-trip', () async {
    final record = await serializer.fetchRecord('siteTypeDiveTypes', 'm-5');
    expect(record, isNotNull);
    expect(record!['diveTypeId'], 'training');
    expect(record['linked'], isTrue);

    await serializer.upsertRecord('siteTypeDiveTypes', {
      ...record,
      'linked': false,
      'updatedAt': 2,
    });
    final merged = await serializer.fetchRecord('siteTypeDiveTypes', 'm-5');
    expect(merged!['linked'], isFalse);

    expect(await serializer.recordIdsFor('siteTypeDiveTypes'), contains('m-5'));
    final batch = await serializer.fetchRecords('siteTypeDiveTypes', [
      'm-5',
      'absent',
    ]);
    expect(batch.keys, ['m-5']);
    expect(batch['m-5']!['linked'], isFalse);

    await serializer.deleteRecord('siteTypeDiveTypes', 'm-5');
    expect(await serializer.fetchRecord('siteTypeDiveTypes', 'm-5'), isNull);
  });

  test('the delta export filters on the row own hlc', () async {
    await (db.update(
      db.siteTypeDiveTypes,
    )..where((t) => t.id.equals('m-5'))).write(
      const SiteTypeDiveTypesCompanion(
        hlc: Value('2026-12-01T00:00:00.000-0000'),
      ),
    );
    Future<int> count(String? watermark) async {
      final payload = await serializer.exportChangeset(
        deviceId: 'device-1',
        hlcWatermark: watermark,
        deletions: const [],
      );
      return payload.data.siteTypeDiveTypes.length;
    }

    expect(await count(null), 1);
    expect(await count('2026-12-02T00:00:00.000-0000'), 0);
  });

  group('two devices that edit the same pair', () {
    Map<String, dynamic> peerCopy(
      String id, {
      required bool linked,
      required int updatedAt,
      String? hlc,
    }) => {
      'id': id,
      'diverId': 'd1',
      'siteTypeId': 'quarry',
      'diveTypeId': 'training',
      'linked': linked,
      'createdAt': 2,
      'updatedAt': updatedAt,
      'hlc': hlc,
    };

    test(
      'converge on one row with the lower id and the later choice',
      () async {
        await serializer.upsertRecord(
          'siteTypeDiveTypes',
          peerCopy('m-0', linked: false, updatedAt: 9),
        );
        final all = await rows();
        expect(all.map((r) => r.id), ['m-0']);
        expect(all.single.linked, isFalse);
      },
    );

    test('keep the local row when its id is lower and it is newer', () async {
      await serializer.upsertRecord(
        'siteTypeDiveTypes',
        peerCopy('m-9', linked: false, updatedAt: 0),
      );
      final all = await rows();
      expect(all.map((r) => r.id), ['m-5']);
      expect(all.single.linked, isTrue);
    });

    test(
      'settle by clock when both copies carry one, not by updatedAt',
      () async {
        await (db.update(
          db.siteTypeDiveTypes,
        )..where((t) => t.id.equals('m-5'))).write(
          const SiteTypeDiveTypesCompanion(
            hlc: Value('2026-12-02T00:00:00.000-0000'),
          ),
        );
        // The peer's copy has the later updatedAt but the earlier clock.
        await serializer.upsertRecord(
          'siteTypeDiveTypes',
          peerCopy(
            'm-0',
            linked: false,
            updatedAt: 9,
            hlc: '2026-12-01T00:00:00.000-0000',
          ),
        );
        final all = await rows();
        expect(all.map((r) => r.id), ['m-0']);
        expect(all.single.linked, isTrue);
      },
    );

    test('a batch carrying both copies lands as one row', () async {
      await serializer.upsertRecords('siteTypeDiveTypes', [
        peerCopy('m-7', linked: false, updatedAt: 3),
        peerCopy('m-8', linked: true, updatedAt: 4),
      ]);
      final all = await rows();
      expect(all, hasLength(1));
      expect(all.single.id, 'm-5');
      expect(all.single.linked, isTrue);
    });
  });
}
