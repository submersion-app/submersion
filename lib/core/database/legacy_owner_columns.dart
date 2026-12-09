import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/owner_link_identity.dart';

/// One pre-v433 owner column and the table its id points at (issue #5272).
typedef _LegacyOwnerColumn = ({String kind, String column, String table});

const List<_LegacyOwnerColumn> _mediaColumns = [
  (kind: 'dive', column: 'dive_id', table: 'dives'),
  (kind: 'site', column: 'site_id', table: 'dive_sites'),
  (kind: 'trip', column: 'trip_id', table: 'trips'),
  (kind: 'equipment', column: 'equipment_id', table: 'equipment'),
  (kind: 'diveCenter', column: 'dive_center_id', table: 'dive_centers'),
];

const List<_LegacyOwnerColumn> _documentColumns = [
  (kind: 'dive', column: 'dive_id', table: 'dives'),
  (kind: 'site', column: 'site_id', table: 'dive_sites'),
  (kind: 'trip', column: 'trip_id', table: 'trips'),
  (kind: 'equipment', column: 'equipment_id', table: 'equipment'),
  (kind: 'course', column: 'course_id', table: 'courses'),
  (kind: 'certification', column: 'certification_id', table: 'certifications'),
  (kind: 'buddy', column: 'buddy_id', table: 'buddies'),
  (kind: 'diveCenter', column: 'dive_center_id', table: 'dive_centers'),
];

/// Moves every non-null pre-v433 owner column on `media` and `documents`
/// into a link row, then clears the column (issue #5272). Returns how many
/// links it created.
///
/// It is the v433 rung, and it runs again after every inbound sync apply:
/// a peer below v433 still sends the old columns (their JSON keys did not
/// change), and this turns what it sent into links.
///
/// - A link id comes from [mediaOwnerLinkId] / [documentOwnerLinkId], so
///   every device folds the same column to the same row.
/// - A link with a tombstone is never made again: a link removed on an
///   upgraded device stays removed when an older peer re-sends the column.
/// - An owner that no longer exists makes no link.
/// - A new link has no hlc, so the next sync's HLC backfill publishes it.
/// - Clearing the column touches neither the item's hlc nor updated_at:
///   the column means nothing from v433, so the cleared value is local.
///
/// Guarded on every table and column, since migration fixtures build
/// partial schemas.
Future<int> foldLegacyOwnerColumns(AppDatabase db) async {
  var created = 0;
  await db.transaction(() async {
    created += await _fold(
      db,
      itemTable: 'media',
      linkTable: 'media_owner_links',
      itemColumn: 'media_id',
      entityType: 'mediaOwnerLinks',
      columns: _mediaColumns,
      linkId: mediaOwnerLinkId,
    );
    created += await _fold(
      db,
      itemTable: 'documents',
      linkTable: 'document_owner_links',
      itemColumn: 'document_id',
      entityType: 'documentOwnerLinks',
      columns: _documentColumns,
      linkId: documentOwnerLinkId,
    );
  });
  return created;
}

Future<int> _fold(
  AppDatabase db, {
  required String itemTable,
  required String linkTable,
  required String itemColumn,
  required String entityType,
  required List<_LegacyOwnerColumn> columns,
  required String Function(String itemId, String kind, String ownerId) linkId,
}) async {
  if (!await _tableExists(db, itemTable) ||
      !await _tableExists(db, linkTable)) {
    return 0;
  }
  final itemColumns = await _columnsOf(db, itemTable);
  final present = [
    for (final c in columns)
      if (itemColumns.contains(c.column)) c,
  ];
  if (present.isEmpty) return 0;

  final rows = await db
      .customSelect(
        'SELECT id, created_at, '
        '${present.map((c) => c.column).join(', ')} FROM $itemTable '
        'WHERE ${present.map((c) => '${c.column} IS NOT NULL').join(' OR ')}',
      )
      .get();
  if (rows.isEmpty) return 0;

  final tombstoned = {
    for (final r
        in await db
            .customSelect(
              'SELECT record_id FROM deletion_log WHERE entity_type = ?',
              variables: [Variable<String>(entityType)],
            )
            .get())
      r.read<String>('record_id'),
  };
  final ownerTables = {
    for (final c in present)
      if (await _tableExists(db, c.table)) c.table,
  };

  var created = 0;
  for (final row in rows) {
    final itemId = row.read<String>('id');
    final createdAt = row.read<int>('created_at');
    for (final c in present) {
      final ownerId = row.readNullable<String>(c.column);
      if (ownerId == null || !ownerTables.contains(c.table)) continue;
      final id = linkId(itemId, c.kind, ownerId);
      if (tombstoned.contains(id)) continue;
      created += await db.customUpdate(
        'INSERT OR IGNORE INTO $linkTable '
        '(id, $itemColumn, ${c.column}, created_at) '
        'SELECT ?, ?, ?, ? WHERE EXISTS '
        '(SELECT 1 FROM ${c.table} WHERE id = ?)',
        variables: [
          Variable<String>(id),
          Variable<String>(itemId),
          Variable<String>(ownerId),
          Variable<int>(createdAt),
          Variable<String>(ownerId),
        ],
        updateKind: UpdateKind.insert,
      );
    }
  }
  await db.customStatement(
    'UPDATE $itemTable SET '
    '${present.map((c) => '${c.column} = NULL').join(', ')} '
    'WHERE ${present.map((c) => '${c.column} IS NOT NULL').join(' OR ')}',
  );
  return created;
}

Future<bool> _tableExists(AppDatabase db, String table) async =>
    (await db
            .customSelect(
              "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
              variables: [Variable<String>(table)],
            )
            .get())
        .isNotEmpty;

Future<Set<String>> _columnsOf(AppDatabase db, String table) async => {
  for (final r in await db.customSelect('PRAGMA table_info($table)').get())
    r.read<String>('name'),
};
