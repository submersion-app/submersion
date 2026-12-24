import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';

import '../../../helpers/test_database.dart';

/// A peer from before v480 exports no checklist_recheck_minutes. The column
/// is NOT NULL, so an unseeded import would throw in DiverSetting.fromJson.
void main() {
  late SyncDataSerializer serializer;
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  test('applies a pre-v480 payload missing the checklist pause', () async {
    await db.customStatement('PRAGMA foreign_keys = OFF');
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diverSettings)
        .insert(
          DiverSettingsCompanion.insert(
            id: 'ds-cr',
            diverId: 'diver-cr',
            createdAt: now,
            updatedAt: now,
          ),
        );
    final exported = await serializer.fetchRecord('diverSettings', 'ds-cr');
    expect(exported, isNotNull);
    expect(exported!['checklistRecheckMinutes'], 10);

    final legacy = Map<String, dynamic>.from(exported)
      ..remove('checklistRecheckMinutes');
    await (db.delete(
      db.diverSettings,
    )..where((t) => t.id.equals('ds-cr'))).go();

    await serializer.upsertRecord('diverSettings', legacy);

    final row = await (db.select(
      db.diverSettings,
    )..where((t) => t.id.equals('ds-cr'))).getSingle();
    expect(row.checklistRecheckMinutes, 10);
  });

  test('a peer row without the key keeps the local choice', () async {
    await db.customStatement('PRAGMA foreign_keys = OFF');
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diverSettings)
        .insert(
          DiverSettingsCompanion.insert(
            id: 'ds-keep',
            diverId: 'diver-keep',
            checklistRecheckMinutes: const Value(30),
            createdAt: now,
            updatedAt: now,
          ),
        );
    final exported = await serializer.fetchRecord('diverSettings', 'ds-keep');
    final legacy = Map<String, dynamic>.from(exported!)
      ..remove('checklistRecheckMinutes')
      ..['updatedAt'] = now + 1000;

    await serializer.upsertRecord('diverSettings', legacy);

    final row = await (db.select(
      db.diverSettings,
    )..where((t) => t.id.equals('ds-keep'))).getSingle();
    expect(row.checklistRecheckMinutes, 30);
  });
}
