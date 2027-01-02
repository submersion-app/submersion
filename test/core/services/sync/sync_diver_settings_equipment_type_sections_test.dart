import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';

import '../../../helpers/test_database.dart';

/// The per-type sections column (v860, issue #4185) rides the diverSettings
/// row, and a peer that predates it does not clear what this device holds.
void main() {
  late SyncDataSerializer serializer;
  late AppDatabase db;

  const json = '{"mask":{"serviceClocks":false}}';

  setUp(() async {
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
    // A placeholder diver_id need not reference a real diver here.
    await db.customStatement('PRAGMA foreign_keys = OFF');
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diverSettings)
        .insert(
          DiverSettingsCompanion.insert(
            id: 'ds',
            diverId: 'diver-1',
            createdAt: now,
            updatedAt: now,
            equipmentTypeSections: const Value(json),
          ),
        );
  });
  tearDown(tearDownTestDatabase);

  Future<String?> stored() async =>
      (await db.select(db.diverSettings).getSingle()).equipmentTypeSections;

  test('exports and re-imports unchanged', () async {
    final exported = await serializer.fetchRecord('diverSettings', 'ds');
    expect(exported!['equipmentTypeSections'], json);
    await db.delete(db.diverSettings).go();
    await serializer.upsertRecord('diverSettings', exported);
    expect(await stored(), json);
  });

  test('a payload from an older peer keeps the value held here', () async {
    final older = {...?await serializer.fetchRecord('diverSettings', 'ds')}
      ..remove('equipmentTypeSections');
    await serializer.upsertRecord('diverSettings', older);
    expect(await stored(), json);
  });

  test('a payload that clears the column clears it here', () async {
    final cleared = {
      ...?await serializer.fetchRecord('diverSettings', 'ds'),
      'equipmentTypeSections': null,
    };
    await serializer.upsertRecord('diverSettings', cleared);
    expect(await stored(), isNull);
  });
}
