import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/owner_link_identity.dart';

/// One pre-v433 owner column and the table its id points at (issue #5272).
typedef LegacyOwnerColumn = ({String kind, String column, String table});

/// The owner columns `media` had before v433.
const List<LegacyOwnerColumn> legacyMediaOwnerColumns = [
  (kind: 'dive', column: 'dive_id', table: 'dives'),
  (kind: 'site', column: 'site_id', table: 'dive_sites'),
  (kind: 'trip', column: 'trip_id', table: 'trips'),
  (kind: 'equipment', column: 'equipment_id', table: 'equipment'),
  (kind: 'diveCenter', column: 'dive_center_id', table: 'dive_centers'),
];

/// The owner columns `documents` had before v433.
const List<LegacyOwnerColumn> legacyDocumentOwnerColumns = [
  (kind: 'dive', column: 'dive_id', table: 'dives'),
  (kind: 'site', column: 'site_id', table: 'dive_sites'),
  (kind: 'trip', column: 'trip_id', table: 'trips'),
  (kind: 'equipment', column: 'equipment_id', table: 'equipment'),
  (kind: 'course', column: 'course_id', table: 'courses'),
  (kind: 'certification', column: 'certification_id', table: 'certifications'),
  (kind: 'buddy', column: 'buddy_id', table: 'buddies'),
  (kind: 'diveCenter', column: 'dive_center_id', table: 'dive_centers'),
];

typedef _Fold = ({
  String itemTable,
  String linkTable,
  String itemColumn,
  String entityType,
  List<LegacyOwnerColumn> columns,
});

const List<_Fold> _folds = [
  (
    itemTable: 'media',
    linkTable: 'media_owner_links',
    itemColumn: 'media_id',
    entityType: 'mediaOwnerLinks',
    columns: legacyMediaOwnerColumns,
  ),
  (
    itemTable: 'documents',
    linkTable: 'document_owner_links',
    itemColumn: 'document_id',
    entityType: 'documentOwnerLinks',
    columns: legacyDocumentOwnerColumns,
  ),
];

/// Installs the v433 owner-column triggers on `media` and `documents`
/// (issue #5272). Whatever writes an old single owner column (a payload
/// from a peer below v433, whose JSON keys did not change, or any raw SQL)
/// gets a link to that owner instead, and the column is cleared:
///
/// - the link id is [mediaOwnerLinkId] / [documentOwnerLinkId], so every
///   device folds a column to the same row;
/// - a link a tombstone says was removed is not made again, so a link
///   removed on an upgraded device stays removed when an older peer
///   re-sends the column;
/// - an owner that does not exist makes no link;
/// - a new link has no hlc, so the next sync's HLC backfill publishes it.
///
/// Idempotent, and guarded on every table and column, since migration
/// fixtures build partial schemas. Triggers are not recursive here (SQLite's
/// default), so clearing the columns does not fire them again.
Future<void> assertLegacyOwnerTriggers(AppDatabase db) async {
  for (final fold in _folds) {
    final present = await _presentColumns(db, fold);
    if (present.isEmpty) continue;
    final body = _triggerBody(fold, present);
    final when = present.map((c) => 'NEW.${c.column} IS NOT NULL').join(' OR ');
    await db.customStatement(
      'CREATE TRIGGER IF NOT EXISTS ${fold.itemTable}_owner_fold_i '
      'AFTER INSERT ON ${fold.itemTable} WHEN $when BEGIN $body END',
    );
    await db.customStatement(
      'CREATE TRIGGER IF NOT EXISTS ${fold.itemTable}_owner_fold_u '
      'AFTER UPDATE OF ${present.map((c) => c.column).join(', ')} '
      'ON ${fold.itemTable} WHEN $when BEGIN $body END',
    );
  }
}

/// Folds every owner column already set into links (the v433 rung):
/// installs the triggers and rewrites each set column in place, which
/// fires them. Returns how many links it created.
Future<int> foldLegacyOwnerColumns(AppDatabase db) async {
  await assertLegacyOwnerTriggers(db);
  var created = 0;
  for (final fold in _folds) {
    final present = await _presentColumns(db, fold);
    if (present.isEmpty) continue;
    final before = await _count(db, fold.linkTable);
    await db.customStatement(
      'UPDATE ${fold.itemTable} SET '
      '${present.map((c) => '${c.column} = ${c.column}').join(', ')} '
      'WHERE ${present.map((c) => '${c.column} IS NOT NULL').join(' OR ')}',
    );
    created += await _count(db, fold.linkTable) - before;
  }
  return created;
}

String _triggerBody(_Fold fold, List<LegacyOwnerColumn> present) {
  final inserts = [
    for (final c in present)
      () {
        final id = ownerLinkIdSql('NEW.id', c.kind, 'NEW.${c.column}');
        return 'INSERT OR IGNORE INTO ${fold.linkTable} '
            '(id, ${fold.itemColumn}, ${c.column}, created_at) '
            'SELECT $id, NEW.id, NEW.${c.column}, NEW.created_at '
            'WHERE NEW.${c.column} IS NOT NULL '
            'AND EXISTS (SELECT 1 FROM ${c.table} WHERE id = NEW.${c.column}) '
            'AND NOT EXISTS (SELECT 1 FROM deletion_log '
            "WHERE entity_type = '${fold.entityType}' AND record_id = $id);";
      }(),
  ];
  final clear =
      'UPDATE ${fold.itemTable} SET '
      '${present.map((c) => '${c.column} = NULL').join(', ')} '
      'WHERE id = NEW.id;';
  return '${inserts.join(' ')} $clear';
}

/// [fold]'s owner columns whose item column and owner table exist, or none
/// when its link table or the deletion log does not.
Future<List<LegacyOwnerColumn>> _presentColumns(
  AppDatabase db,
  _Fold fold,
) async {
  if (!await _tableExists(db, fold.itemTable) ||
      !await _tableExists(db, fold.linkTable) ||
      !await _tableExists(db, 'deletion_log')) {
    return const [];
  }
  final columns = {
    for (final r
        in await db.customSelect('PRAGMA table_info(${fold.itemTable})').get())
      r.read<String>('name'),
  };
  return [
    for (final c in fold.columns)
      if (columns.contains(c.column) && await _tableExists(db, c.table)) c,
  ];
}

Future<int> _count(AppDatabase db, String table) async =>
    (await db.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle())
        .read<int>('n');

Future<bool> _tableExists(AppDatabase db, String table) async =>
    (await db
            .customSelect(
              "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
              variables: [Variable<String>(table)],
            )
            .get())
        .isNotEmpty;
