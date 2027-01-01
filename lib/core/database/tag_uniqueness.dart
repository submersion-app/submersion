/// Tag identity invariants: one `tags` row per (diver scope, name) and one
/// `dive_tags` row per (dive, tag) -- issue #1032.
///
/// Two independent producers used to put the same tag on a dive more than
/// once, and neither table constrained them:
///
///  * `tags` has a uuid primary key minted per device and no index on `name`,
///    so a peer's row for a tag the user already had landed beside it. Two
///    devices that each ran a dive-computer import minted two uuids for the
///    same auto-generated `<Computer> Import <date>` name.
///  * `dive_tags` has a surrogate uuid primary key, so re-running an import
///    (or any blind re-link) added a second row for a pair that already
///    existed.
///
/// Both are now unique indexes. Every writer must therefore be conflict-safe:
/// with an index in place an unguarded duplicate insert THROWS, and a throw
/// inside the sync merge is far worse than the duplicate it replaces.
library;

import 'package:drift/drift.dart';

import 'package:submersion/core/database/table_columns.dart';
import 'package:submersion/core/database/tag_scope_tables.dart';

/// Unique index over `tags`, keyed on (diver scope, case-folded name).
const String kTagsUniqueIndexName = 'idx_tags_diver_name_unique';

/// Unique index over the `dive_tags` junction, keyed on (dive, tag).
const String kDiveTagsUniqueIndexName = 'idx_dive_tags_dive_tag_unique';

/// `diver_id` is NULLABLE, and SQLite treats NULLs as distinct inside a unique
/// index, so a plain `(diver_id, name)` index would not constrain the
/// unassigned-diver rows at all -- exactly the rows an importer creates before
/// a diver is resolved. `COALESCE(diver_id, '')` folds NULL into a single
/// "unassigned" scope so those rows are constrained too.
///
/// `lower(trim(name))` is the full normalization. Every lookup and writer
/// folds at least as much, `unicode_lower(trim(name))`, so the index cannot
/// reject a row the read that decides whether to create a tag let through.
/// The lookups fold more than the index (a non-ASCII capital, #3032), which
/// is the safe direction; the index itself cannot use unicode_lower, an app
/// function that is absent from any connection the app did not open. `trim` is load-bearing rather than
/// cosmetic: matching on a trimmed name while storing the untrimmed one let
/// " Wreck" and "Wreck" exist as two rows that every lookup treats as one --
/// the duplicate this index exists to forbid (PR #1033 review). All three
/// functions are deterministic, which SQLite requires of an expression
/// index.
///
/// Two divers keep their own identically named tags, and an unassigned tag
/// stays distinct from a diver-scoped one of the same name: those are
/// different scopes, not duplicates.
const String kCreateTagsUniqueIndexSql =
    'CREATE UNIQUE INDEX IF NOT EXISTS $kTagsUniqueIndexName '
    "ON tags(COALESCE(diver_id, ''), lower(trim(name)))";

/// One junction row per (dive, tag). The surrogate `id` stays the primary key
/// so a re-inserted row never collides with the tombstone of the row it
/// replaced (the composite-key sync data-loss trap of #347).
const String kCreateDiveTagsUniqueIndexSql =
    'CREATE UNIQUE INDEX IF NOT EXISTS $kDiveTagsUniqueIndexName '
    'ON dive_tags(dive_id, tag_id)';

/// Unique index over the `equipment_tags` junction (v219, issue #1942), one
/// row per (item, tag). Like `site_tags`, the table has the index from the
/// day it exists, so the collapse below only runs on a database that lost it.
const String kEquipmentTagsUniqueIndexName =
    'idx_equipment_tags_equipment_tag_unique';

const String kCreateEquipmentTagsUniqueIndexSql =
    'CREATE UNIQUE INDEX IF NOT EXISTS $kEquipmentTagsUniqueIndexName '
    'ON equipment_tags(equipment_id, tag_id)';

/// Keeps the oldest row of each (item, tag) pair, `id` breaking ties, so
/// every device lands on the same survivor.
const String _collapseDuplicateEquipmentTagPairsSql = '''
  DELETE FROM equipment_tags WHERE rowid IN (
    SELECT rowid FROM (
      SELECT rowid, ROW_NUMBER() OVER (
        PARTITION BY equipment_id, tag_id ORDER BY created_at ASC, id ASC
      ) AS rn FROM equipment_tags
    ) WHERE rn > 1
  )
''';

/// Unique index over the `media_tags` junction (v309, issue #1970), one row
/// per (media item, tag). Like `equipment_tags`, the table has the index from
/// the day it exists, so the collapse below only runs on a database that lost
/// it.
const String kMediaTagsUniqueIndexName = 'idx_media_tags_media_tag_unique';

const String kCreateMediaTagsUniqueIndexSql =
    'CREATE UNIQUE INDEX IF NOT EXISTS $kMediaTagsUniqueIndexName '
    'ON media_tags(media_id, tag_id)';

/// Unique index over the `document_tags` junction (v309, issue #1970), one
/// row per (document, tag).
const String kDocumentTagsUniqueIndexName =
    'idx_document_tags_document_tag_unique';

const String kCreateDocumentTagsUniqueIndexSql =
    'CREATE UNIQUE INDEX IF NOT EXISTS $kDocumentTagsUniqueIndexName '
    'ON document_tags(document_id, tag_id)';

/// Unique index over the `dive_center_tags` junction (v414, issue #5286),
/// one row per (dive centre, tag).
const String kDiveCenterTagsUniqueIndexName =
    'idx_dive_center_tags_center_tag_unique';

const String kCreateDiveCenterTagsUniqueIndexSql =
    'CREATE UNIQUE INDEX IF NOT EXISTS $kDiveCenterTagsUniqueIndexName '
    'ON dive_center_tags(dive_center_id, tag_id)';

/// Unique index over the `buddy_tags` junction (v451, issue #5814), one row
/// per (buddy, tag).
const String kBuddyTagsUniqueIndexName = 'idx_buddy_tags_buddy_tag_unique';

const String kCreateBuddyTagsUniqueIndexSql =
    'CREATE UNIQUE INDEX IF NOT EXISTS $kBuddyTagsUniqueIndexName '
    'ON buddy_tags(buddy_id, tag_id)';

/// Unique index over the `buddy_group_members` junction (v451, issue
/// #5814), one row per (group, buddy).
const String kBuddyGroupMembersUniqueIndexName =
    'idx_buddy_group_members_group_buddy_unique';

const String kCreateBuddyGroupMembersUniqueIndexSql =
    'CREATE UNIQUE INDEX IF NOT EXISTS $kBuddyGroupMembersUniqueIndexName '
    'ON buddy_group_members(group_id, buddy_id)';

/// Index over `buddy_group_members.buddy_id` (v451, issue #5814): a buddy's
/// groups, the merge and delete paths and the buddy delete's cascade look
/// rows up by buddy, which the (group, buddy) index cannot serve.
const String kCreateBuddyGroupMembersBuddyIndexSql =
    'CREATE INDEX IF NOT EXISTS idx_buddy_group_members_buddy '
    'ON buddy_group_members(buddy_id)';

/// Keeps the oldest row of each (parent, tag) pair in [table], `id` breaking
/// ties, so every device lands on the same survivor.
String _collapseDuplicatePairsSql(String table, String parentColumn) =>
    '''
  DELETE FROM $table WHERE rowid IN (
    SELECT rowid FROM (
      SELECT rowid, ROW_NUMBER() OVER (
        PARTITION BY $parentColumn, tag_id ORDER BY created_at ASC, id ASC
      ) AS rn FROM $table
    ) WHERE rn > 1
  )
''';

/// Strips surrounding whitespace from stored tag names.
///
/// The index keys on `lower(trim(name))`, so a stored " Wreck" and a stored
/// "Wreck" already collapse to one slot -- but only one of them can survive,
/// and the survivor should not keep whitespace the user never intended and
/// cannot see. Running this first also means the rows a user reads back match
/// the value every lookup compares against.
const String _normalizeTagNamesSql =
    'UPDATE tags SET name = trim(name) WHERE name <> trim(name)';

/// Tag ids that lose the collapse: every id but the lexically lowest of its
/// (diver scope, case-folded name) group.
const String _losingTagIdsSql = '''
  SELECT id FROM tags WHERE id NOT IN (
    SELECT MIN(id) FROM tags GROUP BY COALESCE(diver_id, ''), lower(trim(name))
  )
''';

/// Repoints every link in [junction] at the surviving tag of its group.
///
/// The survivor is the lexically lowest `id` in the group. It has to be a
/// property of the rows themselves rather than of this device (oldest
/// `created_at` ties inside a single import millisecond, and "the one we had
/// first" differs per device), so every device that runs this, or the
/// equivalent merge-time reconciliation, lands on the same tag.
///
/// The `WHERE EXISTS` guard matters: `tag_id` is NOT NULL, and a row pointing
/// at an already-missing tag would otherwise resolve to NULL and abort the
/// statement. Such a row is left exactly as it is.
///
/// `OR IGNORE` because the junction's unique index can already exist when
/// this runs (`site_tags` has it from the day the table exists): an item
/// holding both the loser and the survivor keeps its survivor row, and
/// [_deleteLinksOnLosingTagsSql] sweeps the skipped one. Before the scope
/// registry (#1942) only `site_tags` had the `OR IGNORE`, and on `dive_tags`
/// that case threw instead.
String _repointToSurvivorSql(TagScopeTable junction) {
  final table = junction.junctionTable;
  return '''
  UPDATE OR IGNORE $table SET tag_id = (
    SELECT MIN(survivor.id) FROM tags survivor, tags mine
    WHERE mine.id = $table.tag_id
      AND COALESCE(survivor.diver_id, '') = COALESCE(mine.diver_id, '')
      AND lower(trim(survivor.name)) = lower(trim(mine.name))
  )
  WHERE EXISTS (SELECT 1 FROM tags t WHERE t.id = $table.tag_id)
''';
}

/// Links the `OR IGNORE` repoint skipped: rows still on a losing tag, whose
/// item already carries the survivor. Deleted before the losing tags go, so
/// the outcome does not depend on foreign keys cascading them.
String _deleteLinksOnLosingTagsSql(TagScopeTable junction) =>
    'DELETE FROM ${junction.junctionTable} '
    'WHERE tag_id IN ($_losingTagIdsSql)';

/// Gives the surviving tag of each group the union of the group's scopes, so
/// collapsing a dive tag and a site tag of the same name keeps both uses
/// (v217, issue #1765). [columns] are the scope flag columns that exist.
String _mergeScopesIntoSurvivorSql(List<String> columns) {
  final assignments = [
    for (final column in columns)
      '$column = (SELECT MAX(o.$column) FROM tags o '
          "WHERE COALESCE(o.diver_id, '') = COALESCE(tags.diver_id, '') "
          'AND lower(trim(o.name)) = lower(trim(tags.name)))',
  ];
  return 'UPDATE tags SET ${assignments.join(', ')}';
}

/// Links in [junction] whose tag no longer exists, for a junction whose
/// registry entry sweeps them ([TagScopeTable.sweepsOrphanLinks]). Runs after
/// the losing tags are gone, so it also catches any their deletion stranded
/// with foreign keys off.
String _deleteOrphanLinksSql(TagScopeTable junction) =>
    'DELETE FROM ${junction.junctionTable} '
    'WHERE tag_id NOT IN (SELECT id FROM tags)';

const String _deleteLosingTagsSql = '''
  DELETE FROM tags WHERE id NOT IN (
    SELECT MIN(id) FROM tags GROUP BY COALESCE(diver_id, ''), lower(trim(name))
  )
''';

/// Keeps one row per (item, tag) in [junction]. `rowid` is a total order, so
/// this can never leave a tie behind. A tie-blind cleanup keyed on
/// `created_at` would, and the unique index created straight afterwards
/// would then abort the whole migration and leave the database unopenable.
String _collapseDuplicateLinksSql(TagScopeTable junction) {
  final table = junction.junctionTable;
  return '''
  DELETE FROM $table WHERE rowid NOT IN (
    SELECT MIN(rowid) FROM $table GROUP BY ${junction.parentColumn}, tag_id
  )
''';
}

Future<bool> _tableExists(DatabaseConnectionUser db, String name) async {
  final rows = await db
      .customSelect(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
        variables: [Variable<String>(name)],
      )
      .get();
  return rows.isNotEmpty;
}

/// Collapses duplicate tags and duplicate links, in the only order that
/// leaves no ties: normalize the names the grouping keys on, give each
/// survivor the union of its group's scopes, repoint every junction in the
/// tag scope registry at the surviving tag, drop the links that repoint
/// skipped, drop the losing tags, sweep orphaned links where the registry
/// asks for it, then collapse the duplicate links the repoint created.
///
/// Idempotent: every statement is a no-op on already-clean data. It runs
/// from the v149 rung, before v217 created `site_tags` and the scope
/// columns, so each junction and each scope column is used only when the
/// schema already has it.
Future<void> collapseDuplicateTags(DatabaseConnectionUser db) async {
  final junctions = <TagScopeTable>[
    for (final junction in tagScopeTables)
      if (await _tableExists(db, junction.junctionTable)) junction,
  ];
  final tagColumns = await tableColumnNames(db, 'tags');
  final scopeColumns = [
    for (final junction in tagScopeTables)
      if (tagColumns.contains(junction.scopeColumn)) junction.scopeColumn,
  ];

  await db.customStatement(_normalizeTagNamesSql);
  if (scopeColumns.isNotEmpty) {
    await db.customStatement(_mergeScopesIntoSurvivorSql(scopeColumns));
  }
  for (final junction in junctions) {
    await db.customStatement(_repointToSurvivorSql(junction));
  }
  for (final junction in junctions) {
    await db.customStatement(_deleteLinksOnLosingTagsSql(junction));
  }
  await db.customStatement(_deleteLosingTagsSql);
  for (final junction in junctions) {
    if (junction.sweepsOrphanLinks) {
      await db.customStatement(_deleteOrphanLinksSql(junction));
    }
  }
  for (final junction in junctions) {
    await db.customStatement(_collapseDuplicateLinksSql(junction));
  }
}

/// Asserts the two uniqueness indexes exist, deduping first so creating them
/// cannot abort.
///
/// Called from the v149 migration, from `onCreate` (a fresh install never runs
/// onUpgrade, and `createAll()` does not build raw-SQL indexes) and from
/// `beforeOpen` as a backstop. When both indexes are already present this
/// costs one `sqlite_master` lookup and does no table scans, so the dedupe is
/// paid once rather than on each full pass.
///
/// Self-guarding on the tables existing so partial migration-test fixture
/// databases pass through unharmed.
Future<void> assertTagUniqueness(DatabaseConnectionUser db) async {
  if (!await _tableExists(db, 'tags')) return;
  if (!await _tableExists(db, 'dive_tags')) return;

  // Compare the stored DDL, not just the index NAME. `CREATE UNIQUE INDEX IF
  // NOT EXISTS` is a no-op against an index of the same name whatever its
  // definition, so a name-only check would silently keep an older keying --
  // which is exactly what a database that ran a pre-release build of this
  // version holds. Dropping and rebuilding is cheap next to a wrong index.
  final present = {
    for (final row
        in await db
            .customSelect(
              "SELECT name, sql FROM sqlite_master WHERE type = 'index' "
              'AND name IN (?, ?)',
              variables: const [
                Variable<String>(kTagsUniqueIndexName),
                Variable<String>(kDiveTagsUniqueIndexName),
              ],
            )
            .get())
      row.read<String>('name'): row.readNullable<String>('sql') ?? '',
  };

  bool matches(String name, String expectedSql) {
    final actual = present[name];
    if (actual == null) return false;
    return _normalizeSql(actual) ==
        _normalizeSql(expectedSql.replaceAll('IF NOT EXISTS ', ''));
  }

  final tagsOk = matches(kTagsUniqueIndexName, kCreateTagsUniqueIndexSql);
  final junctionOk = matches(
    kDiveTagsUniqueIndexName,
    kCreateDiveTagsUniqueIndexSql,
  );
  if (tagsOk && junctionOk) return;

  if (!tagsOk) {
    await db.customStatement('DROP INDEX IF EXISTS $kTagsUniqueIndexName');
  }
  if (!junctionOk) {
    await db.customStatement('DROP INDEX IF EXISTS $kDiveTagsUniqueIndexName');
  }

  await collapseDuplicateTags(db);
  await db.customStatement(kCreateTagsUniqueIndexSql);
  await db.customStatement(kCreateDiveTagsUniqueIndexSql);
}

/// Asserts the `equipment_tags` unique index exists, collapsing duplicate
/// pairs first so creating it cannot abort. One `sqlite_master` lookup when
/// the index is present. Self-guarding on the table existing, so partial
/// migration-test fixtures pass through.
///
/// Called from `onCreate` (`createAll()` never builds raw-SQL indexes), the
/// v219 rung and `beforeOpen`, through `_assertEquipmentTagSchema`.
Future<void> assertEquipmentTagUniqueness(DatabaseConnectionUser db) async {
  if (!await _tableExists(db, 'equipment_tags')) return;
  final present = await db
      .customSelect(
        "SELECT 1 FROM sqlite_master WHERE type = 'index' AND name = ?",
        variables: const [Variable<String>(kEquipmentTagsUniqueIndexName)],
      )
      .get();
  if (present.isNotEmpty) return;
  await db.customStatement(_collapseDuplicateEquipmentTagPairsSql);
  await db.customStatement(kCreateEquipmentTagsUniqueIndexSql);
}

/// Collapses whitespace and case so two spellings of the same DDL compare
/// equal. SQLite stores `sqlite_master.sql` as written, so the comparison has
/// to tolerate formatting rather than demand a byte match.
String _normalizeSql(String sql) =>
    sql.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

/// Asserts the `media_tags` and `document_tags` unique indexes exist,
/// collapsing duplicate pairs first so creating them cannot abort. One
/// `sqlite_master` lookup per index when it is present. Each is skipped when
/// its table does not exist, so partial migration-test fixtures pass through.
///
/// Called from `onCreate` (`createAll()` never builds raw-SQL indexes), the
/// v309 rung and `beforeOpen`, through `_assertMediaAndDocumentTagSchema`.
Future<void> assertMediaAndDocumentTagUniqueness(
  DatabaseConnectionUser db,
) async {
  for (final (table, parentColumn, index, create) in const [
    (
      'media_tags',
      'media_id',
      kMediaTagsUniqueIndexName,
      kCreateMediaTagsUniqueIndexSql,
    ),
    (
      'document_tags',
      'document_id',
      kDocumentTagsUniqueIndexName,
      kCreateDocumentTagsUniqueIndexSql,
    ),
    (
      'dive_center_tags',
      'dive_center_id',
      kDiveCenterTagsUniqueIndexName,
      kCreateDiveCenterTagsUniqueIndexSql,
    ),
    (
      'buddy_tags',
      'buddy_id',
      kBuddyTagsUniqueIndexName,
      kCreateBuddyTagsUniqueIndexSql,
    ),
  ]) {
    if (!await _tableExists(db, table)) continue;
    final present = await db
        .customSelect(
          "SELECT 1 FROM sqlite_master WHERE type = 'index' AND name = ?",
          variables: [Variable<String>(index)],
        )
        .get();
    if (present.isNotEmpty) continue;
    await db.customStatement(_collapseDuplicatePairsSql(table, parentColumn));
    await db.customStatement(create);
  }
}
