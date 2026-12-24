import 'package:drift/drift.dart' show Variable;

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/tag_scope_tables.dart';
import 'package:submersion/core/services/sync/resend_marks.dart';

/// The columns that make a link, by sync entity, for every synced table that
/// gives a link an id of its own and keeps one row per link. Such a table
/// settles two ids for one link on the lower one (issue #2003).
///
/// `trip_site_wishes` is not here: its removals name the pair itself
/// (issue #6119).
const Map<String, List<String>> settledLinkKeys = {
  'diveTags': ['dive_id', 'tag_id'],
  'siteTags': ['site_id', 'tag_id'],
  'equipmentTags': ['equipment_id', 'tag_id'],
  'mediaTags': ['media_id', 'tag_id'],
  'documentTags': ['document_id', 'tag_id'],
  'diveCenterTags': ['dive_center_id', 'tag_id'],
  'buddyTags': ['buddy_id', 'tag_id'],
  'buddyGroupMembers': ['group_id', 'buddy_id'],
  'diveDiveTypes': ['dive_id', 'dive_type_id'],
  'siteSiteTypes': ['site_id', 'site_type_id'],
  'diveDiverRoles': ['dive_id', 'role_id'],
  'diveBuddyRoles': ['dive_id', 'buddy_id', 'role_id'],
  'equipmentShares': ['equipment_id', 'diver_id'],
  'mediaEquipment': ['media_id', 'equipment_id'],
  'tripEquipment': ['trip_id', 'equipment_id'],
  'tripHides': ['trip_id', 'diver_id'],
  'siteHides': ['site_id', 'diver_id'],
  'tripShares': ['trip_id', 'diver_id'],
  'siteShares': ['site_id', 'diver_id'],
  'equipmentSetIncludes': ['set_id', 'included_set_id'],
  'equipmentSetWeightPresets': ['set_id', 'preset_id'],
  'equipmentSetCylinderConfigs': ['set_id', 'config_id'],
};

typedef _Row = ({String id, String? hlc, int? createdAt});

/// Writes incoming links of [entityType], one of [settledLinkKeys] kept in
/// [table], with [apply] and logs a deletion for every id the settling
/// dropped. Without one, the dropped id stays live in the file of the device
/// that made it, and a new device reads the link back from there after it is
/// removed.
///
/// The surviving row takes the latest clock of the copies it stands for, so
/// that a removal of an older one does not take a link made since. Each
/// deletion is dated with the clock its row had, or without one with the time
/// it was made: a later copy under that id, say with a packed item's bag,
/// still arrives and is settled in turn.
///
/// The surviving row has to reach every device the deletion reaches, or a
/// device holding only the dropped id would lose the link, so it is marked
/// for sending ([markForResend]). One in [relinked], whose tag this device
/// replaced as it arrived, is not what its own device published and also
/// needs a new clock.
Future<void> applySettlingLinks(
  AppDatabase db,
  SyncRepository sync,
  String entityType,
  List<Map<String, dynamic>> records, {
  required String table,
  required Set<String> relinked,
  required Future<void> Function() apply,
}) async {
  final columns = settledLinkKeys[entityType]!;

  final idsByLink = <String, Set<String>>{};
  final links = <List<String>>[];
  for (final record in records) {
    final link = _linkOf(columns, record);
    final id = record['id'];
    if (id is! String || link == null) continue;
    (idsByLink[_linkKey(link)] ??= {}).add(id);
    links.add(link);
  }
  final values = _valuesOf(columns, links);
  final before = await _heldRows(db, table, columns, values);
  final contested = {
    for (final MapEntry(key: link, value: ids) in idsByLink.entries)
      if ({...ids, ?before[link]?.id} case final all when all.length > 1)
        link: all,
  };

  final copies = [
    for (final record in records)
      if (record['id'] case final String id)
        if (_linkOf(columns, record) case final link?)
          (
            link: _linkKey(link),
            row: (
              id: id,
              hlc: record['hlc'] as String?,
              createdAt: record['createdAt'] as int?,
            ),
          ),
    for (final MapEntry(key: link, value: row) in before.entries)
      if (idsByLink.containsKey(link)) (link: link, row: row),
  ];
  // The latest copy of each link and of each id.
  final latest = <String, _Row>{};
  final latestOfId = <String, _Row>{};
  for (final (:link, :row) in copies) {
    latest.update(link, (held) => _laterOf(held, row), ifAbsent: () => row);
    latestOfId.update(
      row.id,
      (held) => _laterOf(held, row),
      ifAbsent: () => row,
    );
  }
  // Some of these tables leave a row they already have as it is, its clock
  // included.
  final outdated = {
    for (final MapEntry(key: link, value: row) in before.entries)
      if (latest[link] case final newest? when _isLater(newest, row)) link,
  };

  await apply();
  if (contested.isEmpty && outdated.isEmpty) return;

  final after = await _heldRows(db, table, columns, values);
  for (final link in {...contested.keys, ...outdated}) {
    final (kept, newest) = (after[link], latest[link]!);
    if (kept == null || !_isLater(newest, kept)) continue;
    await db.customStatement('UPDATE $table SET hlc = ? WHERE id = ?', [
      newest.hlc,
      kept.id,
    ]);
  }
  final dropped = <String>{};
  final asPublished = <String>[];
  final unknownElsewhere = <String>[];
  for (final MapEntry(key: link, value: ids) in contested.entries) {
    final kept = after[link];
    // Refused altogether: nothing was settled.
    if (kept == null) continue;
    dropped.addAll(ids.where((id) => id != kept.id));
    (relinked.contains(kept.id) ? unknownElsewhere : asPublished).add(kept.id);
  }
  for (final id in dropped) {
    final (id: _, :hlc, :createdAt) = latestOfId[id]!;
    await sync.logDeletion(
      entityType: entityType,
      recordId: id,
      deletedAt: hlc == null ? createdAt : null,
      relayed: true,
      originHlc: hlc,
    );
    // Its deletion may have met it first, and it is no longer here to send.
    await sync.clearConflict(entityType: entityType, recordId: id);
  }
  await markForResend(db, entityType, asPublished);
  await markForResend(db, entityType, unknownElsewhere, newClock: true);
}

/// Whether [a] has a later clock than [b]. Sync writes canonical, padded
/// clocks, which order as strings.
bool _isLater(_Row a, _Row b) => (a.hlc ?? '').compareTo(b.hlc ?? '') > 0;

_Row _laterOf(_Row a, _Row b) => _isLater(b, a) ? b : a;

/// Drops this device's row of each tag link in [records] that has moved to
/// another tag, so that the incoming one can take its place. A link moves
/// when its device finds two tags of one name and keeps the other. A device
/// where the two names never met has to follow, or it would keep the link on
/// the tag that is gone elsewhere.
///
/// Only a copy with a newer clock moves a link, and only to a tag this device
/// has and offers for such items: any other would be refused as it arrives.
Future<void> dropRetaggedLinks(
  AppDatabase db,
  String entityType,
  List<Map<String, dynamic>> records,
) async {
  final junction = tagScopeTables
      .where((scope) => scope.syncEntity == entityType)
      .firstOrNull;
  if (junction == null) return;
  await db.batch((batch) {
    for (final record in records) {
      final (id, tagId, hlc) = (record['id'], record['tagId'], record['hlc']);
      if (id is! String || tagId is! String || hlc is! String) continue;
      // Sync writes canonical, padded clocks, which order as strings.
      batch.customStatement(
        'DELETE FROM ${junction.junctionTable} '
        'WHERE id = ? AND tag_id <> ? AND (hlc IS NULL OR hlc < ?) '
        'AND EXISTS (SELECT 1 FROM tags '
        'WHERE id = ? AND ${junction.scopeColumn} <> 0)',
        [id, tagId, hlc, tagId],
      );
    }
  });
}

/// The values of [columns] in [record], or null when one is missing.
List<String>? _linkOf(List<String> columns, Map<String, dynamic> record) {
  final link = keyValuesOf(columns, record);
  return link.every((value) => value is String) ? link.cast<String>() : null;
}

/// The distinct values of each of [columns] over [links].
List<Set<String>> _valuesOf(
  List<String> columns,
  Iterable<List<String>> links,
) => [
  for (final (i, _) in columns.indexed) {for (final link in links) link[i]},
];

/// Bound values per column and statement, under SQLite's limit for three
/// columns.
const _chunkSize = 300;

/// The rows held for links between [values], by link. A superset of the
/// links asked for; at most one row each, which the table's unique key sees
/// to.
Future<Map<String, _Row>> _heldRows(
  AppDatabase db,
  String table,
  List<String> columns,
  List<Set<String>> values,
) async {
  final chunks = [
    for (final column in values)
      [
        for (var i = 0; i < column.length; i += _chunkSize)
          column.skip(i).take(_chunkSize).toList(),
      ],
  ];
  // Every combination of one chunk per column.
  final combinations = chunks.fold([<List<String>>[]], (soFar, column) {
    return [
      for (final head in soFar)
        for (final chunk in column) [...head, chunk],
    ];
  });
  final held = <String, _Row>{};
  for (final combination in combinations) {
    final where = [
      for (final (i, column) in columns.indexed)
        '$column IN (${List.filled(combination[i].length, '?').join(', ')})',
    ].join(' AND ');
    final rows = await db
        .customSelect(
          'SELECT id, hlc, created_at, ${columns.join(', ')} '
          'FROM $table WHERE $where',
          variables: [
            for (final chunk in combination)
              for (final value in chunk) Variable.withString(value),
          ],
        )
        .get();
    for (final row in rows) {
      held[_linkKey([for (final c in columns) row.data[c]])] = (
        id: row.read<String>('id'),
        hlc: row.read<String?>('hlc'),
        createdAt: row.read<int?>('created_at'),
      );
    }
  }
  return held;
}

/// Ids are uuids and slugs, none of which holds a line break.
String _linkKey(List<Object?> link) => link.join('\n');
