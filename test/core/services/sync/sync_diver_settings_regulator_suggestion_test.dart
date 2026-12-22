import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';

import '../../../helpers/test_database.dart';

/// Issue #5569. A diver_settings row from a peer older than v434 carries no
/// `suggestRegulatorFromLastDive`. It must hydrate to the column default
/// (on), never to off: an older phone's sync must not turn every diver's
/// regulator suggestion off. A payload that names the switch is applied as
/// sent.
void main() {
  late SyncDataSerializer serializer;
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
    await db.customStatement('PRAGMA foreign_keys = OFF');
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<void> insertRow(String id, {bool? suggest}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    var row = DiverSettingsCompanion.insert(
      id: id,
      diverId: 'diver-$id',
      createdAt: now,
      updatedAt: now,
    );
    if (suggest != null) {
      row = row.copyWith(suggestRegulatorFromLastDive: Value(suggest));
    }
    await db.into(db.diverSettings).insert(row);
  }

  Future<Map<String, dynamic>> exportRow(String id) async =>
      Map<String, dynamic>.from(
        (await serializer.fetchRecord('diverSettings', id))!,
      );

  Future<int> storedValue(String id) async =>
      (await db
              .customSelect(
                'SELECT suggest_regulator_from_last_dive AS v '
                'FROM diver_settings WHERE id = ?',
                variables: [Variable.withString(id)],
              )
              .getSingle())
          .read<int>('v');

  test('a new row from a pre-v434 peer hydrates to on', () async {
    await insertRow('s1');
    final payload = (await exportRow('s1'))
      ..remove('suggestRegulatorFromLastDive');
    await (db.delete(db.diverSettings)..where((t) => t.id.equals('s1'))).go();

    await serializer.upsertRecord('diverSettings', payload);

    expect(await storedValue('s1'), 1);
  });

  test('a payload that turns it off is applied', () async {
    await insertRow('s2', suggest: false);
    final payload = await exportRow('s2');
    expect(payload['suggestRegulatorFromLastDive'], isFalse);
    await (db.delete(db.diverSettings)..where((t) => t.id.equals('s2'))).go();

    await serializer.upsertRecord('diverSettings', payload);

    expect(await storedValue('s2'), 0);
  });
}
