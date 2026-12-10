/// Holding media kept with no place back from older devices (issue #5122),
/// and dive center photos from devices before the center link (issue
/// #1744).
///
/// A build before [heldMediaSchemaVersion] deletes a media row
/// with no dive, site or gear (its orphan sweep, and its dive and site
/// delete cascades) and syncs the delete back. A build before
/// [centerMediaSchemaVersion] does the same to a row whose only link is a
/// dive center, a column it does not know. While such a device is in the
/// library, those rows and their children are left out of every export;
/// [HeldMediaStore] remembers which, so the release can stamp them again.
///
/// A build before [heldTripMediaSchemaVersion] does the same to a photo on a
/// trip itself (issue #1746), which it reads as unlinked.
///
/// One hold covers them all: it switches on while any device is below
/// [heldTripMediaSchemaVersion], the newest of the thresholds. A device that
/// already keeps one kind gets those rows late, only until it updates;
/// nothing is lost, and the export keeps a single hold flag.
library;

import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/held_media_store.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart'
    show SyncData;
import 'package:submersion/core/services/sync/changeset_log/sync_manifest.dart';

/// The first schema whose builds keep media with no dive, site or gear:
/// their orphan sweep and delete cascades spare a row with
/// `retain_in_library` set. A device that publishes an older
/// `writerSchemaVersion` would delete such a row and sync the delete.
const int heldMediaSchemaVersion = 401;

/// The first schema whose builds know `media.dive_center_id` (issue
/// #1744): their orphan sweep spares a row linked only to a dive center.
const int centerMediaSchemaVersion = 417;

/// The first schema whose builds know `media.trip_id` (issue #1746): older
/// builds read a row on a trip and nothing else as unlinked and sweep it.
/// The hold switches on while any device is below it. Numbered 421: main
/// took 417 for the dive center link (#1744) and 418 to 420 since.
const int heldTripMediaSchemaVersion = 421;

/// The sync entities that belong to one media row, keyed by `mediaId`. Held
/// with their row: a build before v1.8.5 drops a child whose row is missing,
/// and never takes it back once the row arrives.
const Set<String> heldMediaChildEntities = {
  'mediaEnrichment',
  'mediaTags',
  'mediaSpecies',
  'mediaPeople',
  'mediaIdentificationRuns',
  'mediaIdentifications',
  'mediaIdentificationCrops',
  // The records it is on (issue #5272): held with it, or a peer gets the
  // links of a photo it does not have and the photo, later, with none.
  'mediaOwnerLinks',
};

/// Whether a device that published [manifest] would delete media the hold
/// covers: kept with no place, linked only to a dive center, or on a trip
/// itself.
bool isOlderThanHeldMedia(SyncManifest manifest) =>
    (manifest.writerSchemaVersion ?? manifest.schemaVersion ?? 0) <
    heldTripMediaSchemaVersion;

/// Whether a delete stamped [hlc] of a row held here is one the diver made:
/// its clock names the device that deleted, and [writerSchemas] (each
/// device's schema, by id) says that device's build keeps media with no
/// place. A delete from an older build is its orphan sweep or a delete
/// cascade, and one from a device not known may be: the row stays.
///
/// [minimumSchema] is the first build that keeps the row: the default for
/// media kept with no place, [centerMediaSchemaVersion] for a row linked
/// only to a dive center, [heldTripMediaSchemaVersion] for a photo on a
/// trip itself.
bool isDeliberateHeldMediaDelete(
  String? hlc,
  Map<String, int> writerSchemas, {
  int minimumSchema = heldMediaSchemaVersion,
}) {
  if (hlc == null || hlc.isEmpty) return false;
  final String deviceId;
  try {
    deviceId = Hlc.parse(hlc).nodeId;
  } on FormatException {
    return false;
  }
  final schema = writerSchemas[deviceId];
  return schema != null && schema >= minimumSchema;
}

/// Whether any of [peers] other than [fencedPeerIds] would delete media the
/// hold covers: kept with no place, or linked only to a dive center.
bool olderPeersPresent(
  Iterable<SyncManifest> peers,
  Set<String> fencedPeerIds,
) => peers.any(
  (m) => !fencedPeerIds.contains(m.deviceId) && isOlderThanHeldMedia(m),
);

/// The media rows an export must leave out. Always the species results of
/// Immich photos not stored (see [unstoredImmichResultIds]). When
/// [holding], also every row kept with no dive, site or gear, every row
/// linked only to a dive center and every row on a trip that is on no
/// dive, each recorded in [HeldMediaStore] so the release finds it.
Future<Set<String>> heldMediaIdsForExport(
  AppDatabase db, {
  required bool holding,
  DateTime Function() now = DateTime.now,
}) async {
  final unstored = await unstoredImmichResultIds(db);
  if (!holding) return unstored;
  final m = db.media;
  final l = db.mediaOwnerLinks;
  // By the owner links (issue #5272).
  Expression<bool> has(GeneratedColumn<String> column) => existsQuery(
    db.selectOnly(l)
      ..addColumns([l.id])
      ..where(l.mediaId.equalsExp(m.id) & column.isNotNull()),
  );
  final rows =
      await (db.selectOnly(m)
            ..addColumns([m.id])
            ..where(
              ((m.retainInLibrary.equals(true) | has(l.diveCenterId)) &
                      has(l.diveId).not() &
                      has(l.siteId).not() &
                      has(l.equipmentId).not()) |
                  (has(l.tripId) & has(l.diveId).not()),
            ))
          .get();
  final ids = {for (final row in rows) row.read(m.id)!};
  await HeldMediaStore(database: db).hold(ids, at: now());
  return {...ids, ...unstored};
}

/// The ids of Immich photos with species results but no media row. They
/// stay on this device: the launch sweep removes them, and storing the
/// photo (on accepting a species) stamps them again for the next export.
Future<Set<String>> unstoredImmichResultIds(AppDatabase db) async {
  final rows = await db
      .customSelect(
        "SELECT media_id FROM media_identification_runs "
        "WHERE media_id LIKE 'immich:%' "
        'AND media_id NOT IN (SELECT id FROM media) '
        'UNION '
        "SELECT media_id FROM media_identifications "
        "WHERE media_id LIKE 'immich:%' "
        'AND media_id NOT IN (SELECT id FROM media)',
      )
      .get();
  return {for (final row in rows) row.read<String>('media_id')};
}

/// Whether a media [row], as an export reads it, is kept with no dive, site
/// or gear. Checked by the row's own state as well as by the ids read at the
/// export's start: a file kept while the export runs is not among those.
bool isUnplacedKeptMediaRow(Map<String, dynamic> row) =>
    (row['retainInLibrary'] == true || row['retainInLibrary'] == 1) &&
    row['diveId'] == null &&
    row['siteId'] == null &&
    row['equipmentId'] == null;

/// Whether a media [row], as an export reads it, is linked only to a dive
/// center: a build before [centerMediaSchemaVersion] sees no link on it.
bool isCenterOnlyMediaRow(Map<String, dynamic> row) =>
    row['diveCenterId'] != null &&
    row['diveId'] == null &&
    row['siteId'] == null &&
    row['equipmentId'] == null;

/// Whether a media [row], as an export reads it, is on a trip itself and on
/// no dive (issue #1746). A build before [heldTripMediaSchemaVersion] sees
/// no trip on it: with no other link it sweeps the row, and with a site or
/// gear it reads the photo as theirs alone, showing it to profiles the trip
/// is hidden from and deleting it with that site or gear. A dive photo goes:
/// that build shows it with its dive.
bool isTripMediaRow(Map<String, dynamic> row) =>
    row['tripId'] != null && row['diveId'] == null;

/// Whether the hold covers a media [row]: kept with no place, linked only
/// to a dive center, or on a trip itself.
bool isHeldCandidateMediaRow(Map<String, dynamic> row) =>
    isUnplacedKeptMediaRow(row) ||
    isCenterOnlyMediaRow(row) ||
    isTripMediaRow(row);

/// The ids of the media rows in [data] the hold covers.
///
/// What each row is on comes from [ownerKeys] (see [mediaOwnerKeys]) when
/// given, else from the link rows [data] carries (issue #5272).
Set<String> unplacedKeptMediaIn(
  SyncData data, {
  Map<String, Map<String, String>>? ownerKeys,
}) {
  final owners = ownerKeys ?? _ownerKeysIn(data);
  return {
    for (final row in data.media)
      if (isHeldCandidateMediaRow({...row, ...?owners[row['id']]}))
        ?row['id'] as String?,
  };
}

/// [mediaOwnerKeys] from the link rows of a payload.
Map<String, Map<String, String>> _ownerKeysIn(SyncData data) {
  const keys = ['diveId', 'siteId', 'tripId', 'equipmentId', 'diveCenterId'];
  final out = <String, Map<String, String>>{};
  for (final link in data.mediaOwnerLinks) {
    final mediaId = link['mediaId'];
    if (mediaId is! String) continue;
    final owners = out.putIfAbsent(mediaId, () => {});
    for (final key in keys) {
      if (link[key] case final String id) owners.putIfAbsent(key, () => id);
    }
  }
  return out;
}

/// Whether [row] of [entityKey] belongs to a media row in [held].
bool isHeldMediaRow(
  String entityKey,
  Map<String, dynamic> row,
  Set<String> held,
) {
  if (held.isEmpty) return false;
  if (entityKey == 'media') return held.contains(row['id']);
  if (heldMediaChildEntities.contains(entityKey)) {
    return held.contains(row['mediaId']);
  }
  return false;
}

/// [data] without the rows of the media in [held] and their children.
SyncData withoutHeldMedia(SyncData data, Set<String> held) {
  if (held.isEmpty) return data;
  final json = data.toJson();
  var changed = false;
  final kept = <String, dynamic>{};
  for (final entry in json.entries) {
    final rows = entry.value;
    if (rows is! List) {
      kept[entry.key] = rows;
      continue;
    }
    final remaining = [
      for (final row in rows)
        if (row is! Map<String, dynamic> ||
            !isHeldMediaRow(entry.key, row, held))
          row,
    ];
    if (remaining.length != rows.length) changed = true;
    kept[entry.key] = remaining;
  }
  return changed ? SyncData.fromJson(kept) : data;
}

/// Each media row's first record of each kind, under the keys an export
/// row used to carry them (`diveId`, `siteId`, `tripId`, `equipmentId`,
/// `diveCenterId`), for the checks above (issue #5272: a row names its
/// records in `media_owner_links`, never in its own columns). [mediaId]
/// narrows it to one row.
Future<Map<String, Map<String, String>>> mediaOwnerKeys(
  AppDatabase db, {
  String? mediaId,
}) async {
  const keys = {
    'dive_id': 'diveId',
    'site_id': 'siteId',
    'trip_id': 'tripId',
    'equipment_id': 'equipmentId',
    'dive_center_id': 'diveCenterId',
  };
  final rows = await db
      .customSelect(
        'SELECT media_id, ${keys.keys.join(', ')} FROM media_owner_links '
        '${mediaId == null ? '' : 'WHERE media_id = ? '}'
        'ORDER BY created_at, id',
        variables: [?mediaId == null ? null : Variable.withString(mediaId)],
      )
      .get();
  final out = <String, Map<String, String>>{};
  for (final r in rows) {
    final owners = out.putIfAbsent(r.read<String>('media_id'), () => {});
    for (final MapEntry(key: column, value: key) in keys.entries) {
      if (r.readNullable<String>(column) case final id?) {
        owners.putIfAbsent(key, () => id);
      }
    }
  }
  return out;
}
