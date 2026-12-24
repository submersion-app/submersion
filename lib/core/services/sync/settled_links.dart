import 'package:drift/drift.dart' show Variable;

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';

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

/// Writes incoming links with [apply] and logs a deletion for every id the
/// settling dropped. Without one, the dropped id stays live in the file of
/// the device that made it, and a new device reads the link back from there
/// after it is removed.
///
/// The surviving row has to reach every device the deletion reaches, or a
/// device holding only the dropped id would lose the link. It is therefore
/// marked for sync when it may be unknown elsewhere: a row of this device
/// with no clock (one a migration made, never published by itself), or one
/// in [relinked], whose tag this device replaced as it arrived.
Future<void> applySettlingLinks(
  AppDatabase db,
  SyncRepository sync,
  String entityType,
  List<Map<String, dynamic>> records, {
  required String? table,
  required Set<String> relinked,
  required Future<void> Function() apply,
}) async {
  final columns = settledLinkKeys[entityType];
  if (columns == null || table == null) return apply();

  final idsByLink = <String, Set<String>>{};
  final values = [for (final _ in columns) <String>{}];
  for (final record in records) {
    final link = [for (final column in columns) record[_wireKey(column)]];
    final id = record['id'];
    if (id is! String || link.any((v) => v is! String)) continue;
    (idsByLink[_linkKey(link)] ??= {}).add(id);
    for (final (i, value) in link.indexed) {
      values[i].add(value as String);
    }
  }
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
