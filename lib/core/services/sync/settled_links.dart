import 'package:drift/drift.dart' show Variable;

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/tag_scope_tables.dart';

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

typedef _Row = ({String id, String? hlc});

/// Writes incoming links of [entityType], one of [settledLinkKeys] kept in
/// [table], with [apply] and logs a deletion for every id the settling
/// dropped. Without one, the dropped id stays live in the file of the device
/// that made it, and a new device reads the link back from there after it is
/// removed.
///
/// The surviving row has to reach every device the deletion reaches, or a
/// device holding only the dropped id would lose the link. It is therefore
/// noted in [replaced]. One that is not what its own device published gets a
/// clock and is marked for sync at once: a row of this device with no clock
/// (one a migration made, never published by itself), or one in [relinked],
/// whose tag this device replaced as it arrived.
Future<void> applySettlingLinks(
  AppDatabase db,
  SyncRepository sync,
  String entityType,
  List<Map<String, dynamic>> records, {
  required String table,
  required Set<String> relinked,
  required ReplacedLinks replaced,
  required Future<void> Function() apply,
}) async {
  final columns = settledLinkKeys[entityType]!;

  final idsByLink = <String, Set<String>>{};
  final linkByKey = <String, List<String>>{};
  for (final record in records) {
    final link = _linkOf(columns, record);
    final id = record['id'];
    if (id is! String || link == null) continue;
    (idsByLink[_linkKey(link)] ??= {}).add(id);
    linkByKey[_linkKey(link)] = link;
  }
  final values = _valuesOf(columns, linkByKey.values);
  final before = await _heldRows(db, table, columns, values);
  final contested = {
    for (final MapEntry(key: link, value: ids) in idsByLink.entries)
      if ({...ids, ?before[link]?.id} case final all when all.length > 1)
        link: all,
  };

  await apply();
  if (contested.isEmpty) return;

  final after = await _heldRows(db, table, columns, values);
  final dropped = <String>{};
  final unknownElsewhere = <String>[];
  for (final MapEntry(key: link, value: ids) in contested.entries) {
    final kept = after[link];
    // Refused altogether: nothing was settled.
    if (kept == null) continue;
    replaced.add(entityType, linkByKey[link]!);
    dropped.addAll(ids.where((id) => id != kept.id));
    final neverPublished = kept.hlc == null && before[link]?.id == kept.id;
    if (neverPublished || relinked.contains(kept.id)) {
      unknownElsewhere.add(kept.id);
    }
  }
  await sync.logDeletions(entityType: entityType, recordIds: dropped);
  await sync.markRecordsPending(
    entityType: entityType,
    recordIds: unknownElsewhere,
    localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
  );
}

/// The links that lost one of their ids in this device's pull. A peer can
/// read the deletion of that id in one file and not the row that took its
/// place, which is in the file of another device: one it has yet to
/// download, or one from an app version it cannot read. So whoever passes a
/// deletion on passes the row on too.
class ReplacedLinks {
  final _links = <String, Map<String, List<String>>>{};

  /// Notes the link of [entityType] that the values [link] make, in the order
  /// of [settledLinkKeys].
  void add(String entityType, List<String> link) =>
      (_links[entityType] ??= {})[_linkKey(link)] = link;

  /// Notes the link that [record] makes, if [entityType] is a link table.
  void addRecord(String entityType, Map<String, dynamic> record) {
    final columns = settledLinkKeys[entityType];
    if (columns == null) return;
    if (_linkOf(columns, record) case final link?) add(entityType, link);
  }

  void clear() => _links.clear();

  /// Marks the row of every noted link that still stands for sync, and
  /// forgets them all. The rows keep their clocks: nothing about the link
  /// changed, and a newer clock would outrank a removal not read yet. Call it
  /// after a pull, since a row marked before that ignores a removal the pull
  /// has yet to read.
  Future<void> resend(
    AppDatabase db,
    SyncRepository sync, {
    required String? Function(String entityType) tableOf,
  }) async {
    final noted = {..._links};
    _links.clear();
    for (final MapEntry(key: entityType, value: links) in noted.entries) {
      final columns = settledLinkKeys[entityType];
      final table = tableOf(entityType);
      if (columns == null || table == null) continue;
      final held = await _heldRows(
        db,
        table,
        columns,
        _valuesOf(columns, links.values),
      );
      await sync.markRecordsPending(
        entityType: entityType,
        recordIds: [for (final link in links.keys) ?held[link]?.id],
        localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
        stampClock: false,
      );
    }
  }
}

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
  final link = [for (final column in columns) record[_wireKey(column)]];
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
          'SELECT id, hlc, ${columns.join(', ')} FROM $table WHERE $where',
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
      );
    }
  }
  return held;
}

/// Ids are uuids and slugs, none of which holds a line break.
String _linkKey(List<Object?> link) => link.join('\n');

String _wireKey(String column) => column.replaceAllMapped(
  RegExp('_([a-z])'),
  (match) => match[1]!.toUpperCase(),
);
