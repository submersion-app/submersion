import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value, Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/query/domain/query_json.dart';
import 'package:submersion/core/query/domain/query_node.dart';

/// v429 (issue #5510): a saved search made with the Refine sheet's old gas
/// chips held an O2 range on any cylinder. The rung rewrites it to the dive's
/// gas class as an edit the next sync publishes (its stamp cleared for
/// backfillMissingHlc), so a peer takes it by its clock and no device has to
/// rewrite what it receives. It adds nothing to the change log.
void main() {
  late int seededEvents;

  final chip = ScopedNode(
    FieldPath(['tanks']),
    ConditionNode(FieldPath(['o2']), QueryOp.gte, const NumberValue(22, null)),
  );
  final other = ScopedNode(
    FieldPath(['tanks']),
    ConditionNode(FieldPath(['o2']), QueryOp.gte, const NumberValue(30, null)),
  );
  final otherJson = jsonEncode(queryNodeToJson(other));

  Future<int> changeLogEvents(AppDatabase db) async =>
      (await db
              .customSelect('SELECT COUNT(*) AS n FROM change_log_events')
              .getSingle())
          .read<int>('n');

  Future<File> databaseAt(int userVersion) async {
    final dir = Directory.systemTemp.createTempSync('v429_saved_query');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(p.join(dir.path, 'submersion.db'));
    final db = AppDatabase(
      NativeDatabase(file, setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);
    for (final (id, json) in [
      ('chip', jsonEncode(queryNodeToJson(chip))),
      ('other', otherJson),
    ]) {
      await db
          .into(db.savedQueries)
          .insert(
            SavedQueriesCompanion.insert(
              id: id,
              subject: 'dives',
              name: id,
              queryJson: json,
              createdAt: 1,
              updatedAt: 22,
              hlc: Value('hlc-$id'),
            ),
          );
    }
    seededEvents = await changeLogEvents(db);
    await db.customStatement('PRAGMA user_version = $userVersion');
    await db.close();
    return file;
  }

  AppDatabase reopen(File file) {
    final db = AppDatabase(
      NativeDatabase(file, setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);
    return db;
  }

  Future<Map<String, Object?>> row(AppDatabase db, String id) async =>
      (await db
              .customSelect(
                'SELECT query_json, updated_at, hlc FROM saved_queries '
                'WHERE id = ?',
                variables: [Variable<String>(id)],
              )
              .getSingle())
          .data;

  test('v429 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(429));
    expect(AppDatabase.migrationVersions, contains(429));
  });

  test('a chip-made saved search becomes the gas class', () async {
    final db = reopen(await databaseAt(428));

    final stored = (await row(db, 'chip'))['query_json']! as String;
    expect(
      queryNodeFromJson((jsonDecode(stored) as Map).cast<String, Object?>()),
      ConditionNode(FieldPath(['gas']), QueryOp.eq, const EnumValue('nitrox')),
    );
    expect((await row(db, 'other'))['query_json'], otherJson);
  });

  test('the rung clears the stamp of a rewritten search only', () async {
    final db = reopen(await databaseAt(428));

    final chipRow = await row(db, 'chip');
    expect(chipRow['hlc'], isNull);
    expect(chipRow['updated_at'] as int, greaterThan(22));
    final otherRow = await row(db, 'other');
    expect(otherRow['hlc'], 'hlc-other');
    expect(otherRow['updated_at'], 22);
  });

  test('the rung adds nothing to the change log', () async {
    final db = reopen(await databaseAt(428));

    expect(await changeLogEvents(db), seededEvents);
  });
}
