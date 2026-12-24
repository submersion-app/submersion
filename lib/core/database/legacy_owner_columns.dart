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
/// - a link that already exists is left as it is. The insert checks for it
///   rather than relying on OR IGNORE, which gives way to the conflict
///   policy of the statement that fires the trigger: under a sync upsert's
///   DO UPDATE that policy is ABORT, so an older peer re-sending a row
///   already folded failed the whole apply (issue #5719);
/// - a link a tombstone says was removed is not made again, so a link
///   removed on an upgraded device stays removed when an older peer
///   re-sends the column;
/// - an owner that does not exist makes no link, and its column is kept:
///   a sync apply can write the item before its owner, and
///   [foldArrivedLegacyOwners] folds it once the owner is there, or clears
///   it once the deletion log says the owner is gone. The trigger reads no
///   owner tombstone itself: adopt applies its rows while the replaced
///   library's tombstones are still logged, and an owner the restore
///   brings back lands after the rows filed under it;
/// - a new link has no hlc, so the next sync's HLC backfill publishes it.
///
/// Idempotent: a trigger whose body differs from this build's is replaced,
/// so an install that made the earlier body gets this one on its next full pass.
/// Guarded on every table and column, since migration fixtures build
/// partial schemas. Recursive triggers are on (the change log needs them),
/// so clearing the columns fires the update trigger again; it does nothing
/// then, since no column it would fold is left.
Future<void> assertLegacyOwnerTriggers(AppDatabase db) async {
  for (final fold in _folds) {
    final present = await _presentColumns(db, fold);
    if (present.isEmpty) continue;
    final body = _triggerBody(fold, present);
    // Only a column whose owner exists starts a fold. The change log turns
    // recursive triggers on, so the clear below fires these triggers again,
    // and a kept column must not start the fold over.
    final when = present
        .map(
          (c) =>
              '(NEW.${c.column} IS NOT NULL AND '
              '${_ownerExists(c, 'NEW.${c.column}')})',
        )
        .join(' OR ');
    await _replaceTriggers(db, {
      '${fold.itemTable}_owner_fold_i':
          'AFTER INSERT ON ${fold.itemTable} WHEN $when BEGIN $body END',
      '${fold.itemTable}_owner_fold_u':
          'AFTER UPDATE OF ${present.map((c) => c.column).join(', ')} '
          'ON ${fold.itemTable} WHEN $when BEGIN $body END',
    });
  }
}

/// Creates each trigger of [definitions] (name to definition), replacing
/// the set when any is stored with another definition.
///
/// The replacement is one transaction: both database isolates run the
/// open-time backstop, and a write the other connection commits while a
/// trigger is dropped, or while only one of the pair is new, would skip the
/// fold or run the old body. A transaction holds the write lock from its
/// first drop to its commit, so no other write lands in between. The create
/// is IF NOT EXISTS, so the isolate that comes second keeps the identical
/// pair the first made.
Future<void> _replaceTriggers(
  AppDatabase db,
  Map<String, String> definitions,
) async {
  // SQLite stores a CREATE without its IF NOT EXISTS.
  final stored = {
    for (final r
        in await db
            .customSelect(
              "SELECT name, sql FROM sqlite_master WHERE type = 'trigger' "
              'AND name IN (${definitions.keys.map((_) => '?').join(', ')})',
              variables: [for (final n in definitions.keys) Variable(n)],
            )
            .get())
      r.read<String>('name'): r.read<String?>('sql'),
  };
  final current = definitions.entries.every(
    (e) => stored[e.key] == 'CREATE TRIGGER ${e.key} ${e.value}',
  );
  if (current) return;
  await db.transaction(() async {
    for (final name in definitions.keys) {
      await db.customStatement('DROP TRIGGER IF EXISTS $name');
    }
    for (final MapEntry(key: name, value: definition) in definitions.entries) {
      await db.customStatement(
        'CREATE TRIGGER IF NOT EXISTS $name $definition',
      );
    }
  });
}

/// Folds every owner column already set into links (the v433 rung, and the
/// open-time backstop): installs the triggers and rewrites each set column
/// in place, which fires them.
///
/// A column with a foreign key whose owner does not exist is cleared in the
/// same statement, since it would fail the immediate check. One without a
/// key (`media.equipment_id`, `trip_id` and `dive_center_id` on an install
/// that added them by ALTER TABLE) is kept unless the deletion log says its
/// owner is gone: no repair holds it, so the apply that brings its owner
/// folds it, after any number of opens (issue #5719). Returns how many links
/// it created.
Future<int> foldLegacyOwnerColumns(AppDatabase db) async {
  await assertLegacyOwnerTriggers(db);
  final keyed = {
    for (final fold in _folds) fold.itemTable: await _keyedColumns(db, fold),
  };
  return _refold(db, (fold, c) {
    final column = '${fold.itemTable}.${c.column}';
    return keyed[fold.itemTable]!.contains(c.column)
        ? 'CASE WHEN ${_ownerExists(c, column)} '
              'THEN ${c.column} ELSE NULL END'
        : _keptUnlessDeleted(c, column);
  });
}

/// The columns of [fold]'s item table that have a foreign key.
Future<Set<String>> _keyedColumns(AppDatabase db, _Fold fold) async => {
  for (final r
      in await db
          .customSelect('PRAGMA foreign_key_list(${fold.itemTable})')
          .get())
    r.read<String>('from'),
};

/// Settles the old owner columns an apply kept (issue #5719): folds each
/// whose owner now exists, and clears each whose owner the deletion log
/// says is gone. A sync apply writes a peer's rows in the order its payload
/// lists them, which puts `media` and `documents` before trips, courses and
/// dive centers, so the trigger saw no owner and kept the column.
///
/// Run inside an apply's deferred foreign keys, once its rows have landed:
/// after a batch apply, before its repair holds what is still missing (a
/// held column the repair writes back fires the trigger itself), and after
/// a conflict resolution writes one row, since a column with no foreign key
/// has no hold to write it back. [writtenEntityType] names that one row's
/// type, and only the columns it can settle are read: a row of an owner
/// table settles the columns naming that kind, a media or document row its
/// own columns, and any other row none. Each column is probed by its own
/// index, so a long list of conflicts reads no whole table per row. Returns
/// how many links it created.
Future<int> foldArrivedLegacyOwners(
  AppDatabase db, {
  String? writtenEntityType,
}) => _refold(
  db,
  (fold, c) => _keptUnlessDeleted(c, '${fold.itemTable}.${c.column}'),
  include: writtenEntityType == null
      ? null
      : (fold, c) =>
            writtenEntityType == fold.itemTable ||
            writtenEntityType == _ownerEntityTypes[c.table],
);

/// Sets each old owner column still set to [value], which fires the
/// triggers, and counts the links that made. [include] narrows the columns
/// read and written. A table with none of them set, as every table is once
/// the fold is done, is skipped before the schema reads and link counts:
/// this runs on a full pass and after every apply.
Future<int> _refold(
  AppDatabase db,
  String Function(_Fold fold, LegacyOwnerColumn c) value, {
  bool Function(_Fold fold, LegacyOwnerColumn c)? include,
}) async {
  var created = 0;
  for (final fold in _folds) {
    bool wanted(LegacyOwnerColumn c) => include?.call(fold, c) ?? true;
    final columns = fold.columns.where(wanted).toList();
    if (columns.isEmpty) continue;
    if (!await _anyColumnSet(db, fold, columns)) continue;
    final present = (await _presentColumns(db, fold)).where(wanted).toList();
    if (present.isEmpty) continue;
    final before = await _count(db, fold.linkTable);
    await db.customStatement(
      'UPDATE ${fold.itemTable} SET '
      '${present.map((c) => '${c.column} = ${value(fold, c)}').join(', ')} '
      'WHERE ${_anySet(fold, present)}',
    );
    created += await _count(db, fold.linkTable) - before;
  }
  return created;
}

/// Whether any row of [fold]'s item table has one of [columns] set. One
/// probe per column, so each reads that column's index; ORed together in
/// one WHERE they read the whole table. A partial schema without one of
/// [columns] reads as set and goes on to [_presentColumns].
Future<bool> _anyColumnSet(
  AppDatabase db,
  _Fold fold,
  List<LegacyOwnerColumn> columns,
) async {
  final probes = [
    for (final c in columns)
      'EXISTS (SELECT 1 FROM ${fold.itemTable} '
          'WHERE ${c.column} IS NOT NULL)',
  ];
  try {
    final row = await db
        .customSelect('SELECT ${probes.join(' OR ')} AS any_set')
        .getSingle();
    return row.read<int>('any_set') != 0;
  } on Exception {
    return true;
  }
}

/// The rows of [fold]'s item table with one of [present] set. Each column
/// gives its rowids from its own index; the same columns ORed in one WHERE
/// read the whole table, which a column kept for an owner still to come
/// would then cost every apply and every full pass.
String _anySet(_Fold fold, List<LegacyOwnerColumn> present) {
  final rowids = legacyOwnerSetRowids(fold.itemTable, [
    for (final c in present) c.column,
  ]);
  return 'rowid IN ($rowids)';
}

/// A query for the rowids of [table] with any of [columns] set: one
/// covering index search per column. A column without an index is scanned,
/// with the same result.
String legacyOwnerSetRowids(String table, Iterable<String> columns) => columns
    .map((c) => 'SELECT rowid FROM $table WHERE $c IS NOT NULL')
    .join(' UNION ALL ');

/// Whether the [c] owner [ownerId] names exists. [ownerId] is qualified,
/// since an owner table can have a column of the same name (`dives` has a
/// `trip_id`).
String _ownerExists(LegacyOwnerColumn c, String ownerId) =>
    'EXISTS (SELECT 1 FROM ${c.table} WHERE ${c.table}.id = $ownerId)';

/// [column] as it stands, or null when its owner is gone for good: not
/// here, and the deletion log says some device deleted it. Read only once
/// an apply's rows have landed, so an owner the apply brought back counts
/// as here whatever an older tombstone says. The foreign-key repair drops
/// a hold on a tombstoned parent the same way; a column with no foreign
/// key has only this to clear it.
String _keptUnlessDeleted(LegacyOwnerColumn c, String column) =>
    'CASE WHEN NOT ${_ownerExists(c, column)} AND EXISTS (SELECT 1 FROM '
    "deletion_log WHERE deletion_log.entity_type = '${_ownerEntityTypes[c.table]!}' "
    'AND deletion_log.record_id = $column) THEN NULL ELSE ${c.column} END';

/// The sync entity type of each owner table, as the deletion log names it.
const Map<String, String> _ownerEntityTypes = {
  'dives': 'dives',
  'dive_sites': 'diveSites',
  'trips': 'trips',
  'equipment': 'equipment',
  'courses': 'courses',
  'certifications': 'certifications',
  'buddies': 'buddies',
  'dive_centers': 'diveCenters',
};

String _triggerBody(_Fold fold, List<LegacyOwnerColumn> present) {
  final inserts = [
    for (final c in present)
      () {
        final id = ownerLinkIdSql('NEW.id', c.kind, 'NEW.${c.column}');
        return 'INSERT OR IGNORE INTO ${fold.linkTable} '
            '(id, ${fold.itemColumn}, ${c.column}, created_at) '
            'SELECT $id, NEW.id, NEW.${c.column}, NEW.created_at '
            'WHERE NEW.${c.column} IS NOT NULL '
            'AND ${_ownerExists(c, 'NEW.${c.column}')} '
            'AND NOT EXISTS (SELECT 1 FROM ${fold.linkTable} '
            'WHERE id = $id OR (${fold.itemColumn} = NEW.id '
            'AND ${c.column} = NEW.${c.column})) '
            'AND NOT EXISTS (SELECT 1 FROM deletion_log '
            "WHERE entity_type = '${fold.entityType}' AND record_id = $id);";
      }(),
  ];
  // A column whose owner is not here yet is kept for
  // [foldArrivedLegacyOwners].
  final cleared = [
    for (final c in present)
      '${c.column} = CASE WHEN '
          '${_ownerExists(c, '${fold.itemTable}.${c.column}')} '
          'THEN NULL ELSE ${c.column} END',
  ];
  final clear =
      'UPDATE ${fold.itemTable} SET ${cleared.join(', ')} WHERE id = NEW.id;';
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
