import 'package:drift/drift.dart' show Value;

import 'package:submersion/features/media/data/parsers/manifest_entry.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/manifest_duplicate_merge.dart';
import 'package:submersion/features/media/data/services/manifest_entry_rekey.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

/// The photo a Synology API URL names across every album of its NAS:
/// origin, prefix and item id, without the share code (issue #5983). Null
/// for any other URL.
String? synologyNasItemIdentity(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return null;
  final link = SynologyShareLink.tryParseApiUri(uri);
  final id = link == null ? null : SynologyShareLink.itemIdOf(uri);
  return id == null ? null : 'synology-nas|${link!.nasKey}|$id';
}

/// Who owns a row of another album, as far as this device knows.
enum CrossAlbumOwner {
  /// A subscription this device has.
  live,

  /// A subscription that was deleted (its tombstone is here), or none.
  gone,

  /// A subscription this device has not received yet: neither its row nor
  /// a tombstone. The row is its owner's, and stays untouched.
  unknown,
}

/// A row of the same NAS outside the album being polled.
typedef CrossAlbumRow = ({MediaItem row, CrossAlbumOwner owner});

/// How the entries an album does not hold yet split up against the rows
/// of the other albums on the same NAS.
class CrossAlbumPlan {
  const CrossAlbumPlan({
    required this.heldElsewhere,
    required this.takeOver,
    required this.fresh,
  });

  /// Entries whose photo another album already holds: imported by nobody.
  final List<ManifestEntry> heldElsewhere;

  /// Rows the album takes over, keyed by row id, with the entry each one
  /// now stands for: missing rows of other albums and rows of deleted ones.
  final Map<String, ({MediaItem row, ManifestEntry entry})> takeOver;

  /// Entries no album has: imported as before.
  final List<ManifestEntry> fresh;

  static const empty = CrossAlbumPlan(
    heldElsewhere: [],
    takeOver: {},
    fresh: [],
  );
}

/// Splits [entries] (what the album does not hold yet) against [others],
/// the rows of the same NAS outside it.
///
/// An entry whose photo has an active row of a live album, or any row of an
/// album not received yet, is held elsewhere. Otherwise a missing row of a
/// live album or a row of a deleted one is taken over, the oldest first so
/// every device picks the same. Entries with no Synology identity, and those
/// no row knows, are fresh.
CrossAlbumPlan planSynologyCrossAlbum(
  List<ManifestEntry> entries,
  List<CrossAlbumRow> others,
) {
  if (entries.isEmpty) return CrossAlbumPlan.empty;
  final byItem = <String, List<CrossAlbumRow>>{};
  for (final other in others) {
    final url = other.row.url;
    final item = url == null ? null : synologyNasItemIdentity(url);
    if (item == null) continue;
    (byItem[item] ??= []).add(other);
  }
  final held = <ManifestEntry>[];
  final takeOver = <String, ({MediaItem row, ManifestEntry entry})>{};
  final fresh = <ManifestEntry>[];
  for (final entry in entries) {
    final item = synologyNasItemIdentity(entry.url);
    final candidates = item == null ? null : byItem[item];
    if (candidates == null || candidates.isEmpty) {
      fresh.add(entry);
      continue;
    }
    final holds = candidates.any(
      (c) =>
          c.owner == CrossAlbumOwner.unknown ||
          (c.owner == CrossAlbumOwner.live && !c.row.isOrphaned),
    );
    if (holds) {
      held.add(entry);
      continue;
    }
    final free = [
      for (final c in candidates)
        if (!takeOver.containsKey(c.row.id)) c.row,
    ]..sort(_oldestFirst);
    if (free.isEmpty) {
      fresh.add(entry);
    } else {
      takeOver[free.first.id] = (row: free.first, entry: entry);
    }
  }
  return CrossAlbumPlan(heldElsewhere: held, takeOver: takeOver, fresh: fresh);
}

/// [rows] without those on another diver's dive than [diverId]'s: in a
/// logbook of several divers, each diver's album keeps its own row of a
/// photo they share, and neither holds it for the other. A row with no
/// dive, or on a dive with no diver, stays; a null [diverId] keeps all.
Future<List<CrossAlbumRow>> sameDiverRows(
  List<CrossAlbumRow> rows,
  String? diverId,
  Future<String?> Function(String diveId) diverOf,
) async {
  if (diverId == null || rows.isEmpty) return rows;
  final owners = <String, String?>{};
  final kept = <CrossAlbumRow>[];
  for (final r in rows) {
    final dive = r.row.diveId;
    if (dive != null) {
      final owner = owners.containsKey(dive)
          ? owners[dive]
          : (owners[dive] = await diverOf(dive));
      if (owner != null && owner != diverId) continue;
    }
    kept.add(r);
  }
  return kept;
}

/// Copies of one photo held by more than one live album of a NAS (made
/// before #5983, or by a device on an older version), each paired with the
/// row that keeps the photo: the oldest active one, so every device merges
/// the same way. Only copies on the same dive are paired: two divers'
/// rows of a shared photo, or a photo the diver put on two dives, stay
/// apart. A group without an active row, or whose files disagree, is left
/// alone. [rows] are rows of active albums only.
List<ManifestDuplicate> findSynologyCrossAlbumCopies(Iterable<MediaItem> rows) {
  final byItem = <String, List<MediaItem>>{};
  for (final row in rows) {
    final url = row.url;
    final item = url == null ? null : synologyNasItemIdentity(url);
    final dive = row.diveId;
    if (item == null || row.subscriptionId == null || dive == null) continue;
    (byItem['$item|$dive'] ??= []).add(row);
  }
  final pairs = <ManifestDuplicate>[];
  for (final group in byItem.values) {
    if (group.length < 2) continue;
    if (group.map((r) => r.subscriptionId).toSet().length < 2) continue;
    final active = group.where((r) => !r.isOrphaned).toList()
      ..sort(_oldestFirst);
    if (active.isEmpty) continue;
    final keeper = active.first;
    for (final copy in group) {
      if (copy.id == keeper.id) continue;
      if (copy.subscriptionId == keeper.subscriptionId) continue;
      if (_filesDisagree(copy, keeper)) continue;
      pairs.add((missing: copy, twin: keeper));
    }
  }
  return pairs;
}

/// Whether [copy] and [keeper], read again now, are still two albums'
/// copies of one photo: different subscriptions, the same NAS item on the
/// same dive, the keeper active, the files not disagreeing.
bool stillSynologyCrossAlbumCopy(MediaItem copy, MediaItem keeper) {
  if (keeper.isOrphaned) return false;
  if (copy.diveId == null || copy.diveId != keeper.diveId) return false;
  final a = copy.subscriptionId;
  final b = keeper.subscriptionId;
  if (a == null || b == null || a == b) return false;
  final item = copy.url == null ? null : synologyNasItemIdentity(copy.url!);
  if (item == null) return false;
  return item == synologyNasItemIdentity(keeper.url ?? '') &&
      !_filesDisagree(copy, keeper);
}

/// Moves the rows of [takeOver] under [subscriptionId], each with the key
/// and URL of the entry it now stands for (the old album's URL may name a
/// share that no longer exists), and clears a missing mark, guarded on the
/// verification stamp read with the row. The dive link and everything the
/// user added stay. Returns how many rows moved.
Future<int> takeOverSynologyRows(
  MediaRepository mediaRepo,
  Map<String, ({MediaItem row, ManifestEntry entry})> takeOver,
  String subscriptionId,
) async {
  if (takeOver.isEmpty) return 0;
  await mediaRepo.adoptManifestEntries({
    for (final MapEntry(key: id, value: v) in takeOver.entries)
      id: v.entry.entryKey,
  }, subscriptionId);
  for (final (:row, :entry) in takeOver.values) {
    final before = row.copyWith(entryKey: entry.entryKey);
    await mediaRepo.updateManifestFields(
      before,
      before.copyWith(
        url: entry.url,
        takenAt: entry.takenAt ?? row.takenAt,
        width: entry.width ?? row.width,
        height: entry.height ?? row.height,
        durationSeconds: entry.durationSeconds ?? row.durationSeconds,
        originalFilename: row.originalFilename ?? entry.filename,
      ),
    );
    if (row.isOrphaned) {
      await mediaRepo.markOrphaned(
        row.id,
        false,
        ifLastVerifiedAt: Value(row.lastVerifiedAt),
      );
    }
  }
  return takeOver.length;
}

int _oldestFirst(MediaItem a, MediaItem b) {
  final byAge = a.createdAt.compareTo(b.createdAt);
  return byAge != 0 ? byAge : a.id.compareTo(b.id);
}

bool _filesDisagree(MediaItem a, MediaItem b) => manifestFilesDisagree(
  (name: a.originalFilename, width: a.width, height: a.height),
  (name: b.originalFilename, width: b.width, height: b.height),
);
