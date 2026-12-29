import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/open_check/expected_structure.dart';
import 'package:submersion/core/utils/build_info.dart';

/// Raise this when an open-time routine changes what it does and the
/// structure does not change with it, so every database runs the full pass
/// once more. A release does that by itself through its build date; this
/// covers builds that carry none.
const int kFullPassRevision = 1;

/// Identifies this build's full open pass: a database holding the same stamp
/// has already been through it.
String openStampFor(AppDatabase db, {String buildDate = buildDateDefine}) {
  final expected = expectedStructure(db);
  final tables = expected.tables.keys.toList()..sort();
  final lines = <String>[
    'schema ${AppDatabase.currentSchemaVersion}',
    'build $buildDate',
    'revision $kFullPassRevision',
    for (final table in tables)
      for (final column in expected.tables[table]!.keys.toList()..sort())
        '$table.$column ${expected.tables[table]![column]}',
    ...expected.indexes.toList()..sort(),
    ...expected.triggers.toList()..sort(),
    ...kLeftoverStructure.toList()..sort(),
  ];
  return sha256.convert(utf8.encode(lines.join('\n'))).toString();
}

/// The one row of `open_check`.
abstract final class OpenCheckStore {
  static Future<({String? stamp, bool repairsOwed})> read(
    DatabaseConnectionUser db,
  ) async {
    final row = await db
        .customSelect('SELECT stamp, repairs_owed FROM open_check WHERE id = 1')
        .getSingleOrNull();
    return (
      stamp: row?.read<String?>('stamp'),
      repairsOwed: row?.read<bool>('repairs_owed') ?? false,
    );
  }

  static Future<void> saveStamp(DatabaseConnectionUser db, String stamp) =>
      db.customStatement(
        'INSERT INTO open_check (id, stamp, checked_at) VALUES (1, ?, ?) '
        'ON CONFLICT(id) DO UPDATE SET stamp = excluded.stamp, '
        'checked_at = excluded.checked_at',
        [stamp, DateTime.now().millisecondsSinceEpoch],
      );

  static Future<void> clearStamp(DatabaseConnectionUser db) => db
      .customStatement('UPDATE open_check SET stamp = NULL, checked_at = NULL');

  static Future<void> setRepairsOwed(DatabaseConnectionUser db, bool owed) =>
      db.customStatement(
        'INSERT INTO open_check (id, repairs_owed) VALUES (1, ?) '
        'ON CONFLICT(id) DO UPDATE SET repairs_owed = excluded.repairs_owed',
        [owed ? 1 : 0],
      );
}
