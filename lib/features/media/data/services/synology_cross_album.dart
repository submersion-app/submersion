import 'package:drift/drift.dart' show Value;

import 'package:submersion/features/media/data/parsers/manifest_entry.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/manifest_entry_rekey.dart';
import 'package:submersion/features/media/data/synology/synology_album_source.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

/// The photo a Synology API URL names across every album of its NAS:
/// origin and item id, without the share code (issue #5983). Null for any
/// other URL. The identity rows of one album are matched by, too.
String? synologyNasItemIdentity(String url) => manifestItemIdentity(url);

/// Who owns a row of another album, as far as this device knows. For a row
/// that shows its photo through another album's share, that album decides:
/// see `SynologyNasRows.otherAlbumsOf`.
enum CrossAlbumOwner {
  /// A subscription this device polls.
  live,

  /// A subscription this device polls and has not been able to read for a
  /// while, or never: its share was revoked, or its password is not saved
  /// here (passwords stay on the device). Its rows do not load here.
  unreadable,

  /// Any of the others, but the row shows its photo through the share of
  /// another album, which this device cannot read. The row does not load
  /// here, and its own album, which does not list the photo, never notices.
  cutOff,

  /// A subscription the diver paused, or a one-off import's.
  paused,

  /// A subscription that was deleted, or none.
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
/// album not received yet, is held elsewhere, unless that row shows a
/// preview (its album allows no downloads) and the entry the original.
/// Otherwise the row is taken over: an active one first, then the oldest,
/// so every device picks the same. Entries with no Synology identity, and
/// those no row knows, are fresh; a row that shows another file
/// ([synologyEntryDisagrees]) is another photo.
///
/// [takesOver] false is for a one-off import, which moves no rows: what a
/// live or paused album shows is held, and anything else is imported.
CrossAlbumPlan planSynologyCrossAlbum(
  List<ManifestEntry> entries,
  List<CrossAlbumRow> others, {
  bool takesOver = true,
}) {
  if (entries.isEmpty) return CrossAlbumPlan.empty;
  final byItem = <String, List<CrossAlbumRow>>{};
  for (final other in others) {
    final item = synologyItemOf(other.row);
    if (item == null) continue;
    (byItem[item] ??= []).add(other);
  }
  final held = <ManifestEntry>[];
  final takeOver = <String, ({MediaItem row, ManifestEntry entry})>{};
  final fresh = <ManifestEntry>[];
  for (final entry in entries) {
    final item = synologyNasItemIdentity(entry.url);
    final candidates = [
      for (final c in byItem[item] ?? const <CrossAlbumRow>[])
        if (!synologyEntryDisagrees(c.row, entry)) c,
    ];
    if (candidates.any((c) => _holds(c, entry, takesOver: takesOver))) {
      held.add(entry);
      continue;
    }
    final free = [
      if (takesOver)
        for (final c in candidates)
          if (!takeOver.containsKey(c.row.id)) c.row,
    ]..sort(_activeThenOldest);
    if (free.isEmpty) {
      fresh.add(entry);
    } else {
      takeOver[free.first.id] = (row: free.first, entry: entry);
    }
  }
  return CrossAlbumPlan(heldElsewhere: held, takeOver: takeOver, fresh: fresh);
}

bool _holds(CrossAlbumRow c, ManifestEntry entry, {required bool takesOver}) {
  if (c.owner == CrossAlbumOwner.unknown) return true;
  if (c.row.isOrphaned) return false;
  if (!takesOver) {
    return c.owner == CrossAlbumOwner.live || c.owner == CrossAlbumOwner.paused;
  }
  return c.owner == CrossAlbumOwner.live &&
      (_offersOriginal(c.row.url) || !_offersOriginal(entry.url));
}

/// The NAS item [row] shows, as [synologyNasItemIdentity] gives it.
String? synologyItemOf(MediaItem row) {
  final url = row.url;
  return url == null ? null : synologyNasItemIdentity(url);
}

/// The items [entries] name, as [synologyNasItemIdentity] gives them.
Set<String> synologyItemsOf(Iterable<ManifestEntry> entries) => {
  for (final e in entries) ?synologyNasItemIdentity(e.url),
};

/// Whether [entry] cannot be the file [row] shows although both name one
/// item: a rebuilt Synology database gives its ids out again. The same
/// capture time and size are the same file whatever it is called: a row
/// keeps the name it was imported with when the file is renamed.
bool synologyEntryDisagrees(MediaItem row, ManifestEntry entry) =>
    !_sameFileKey(row.entryKey, entry.entryKey) &&
    synologyFactsDisagree(row, entry);

/// Whether the file name or pixel size of [row] and [entry] differ.
bool synologyFactsDisagree(MediaItem row, ManifestEntry entry) =>
    manifestFilesDisagree(
      (name: row.originalFilename, width: row.width, height: row.height),
      (name: entry.filename, width: entry.width, height: entry.height),
    );

bool _sameFileKey(String? a, String? b) {
  final file = synologyFileKeyOf(a);
  return file != null && file == synologyFileKeyOf(b);
}

bool _offersOriginal(String? url) {
  final uri = url == null ? null : Uri.tryParse(url);
  return uri != null && SynologyShareLink.offersOriginal(uri);
}

/// [rows] without those on another diver's dive than [diverId]'s: in a
/// logbook of several divers, each diver's album keeps its own row of a
/// photo they share, and neither holds it for the other. A row with no
/// dive, or on any dive of the diver's or of no diver, stays; a null
/// [diverId] keeps all.
///
/// [diversOf] is asked once for every dive, so a NAS with thousands of
/// photos costs one lookup.
Future<List<CrossAlbumRow>> sameDiverRows(
  List<CrossAlbumRow> rows,
  String? diverId,
  Future<Map<String, String?>> Function(Set<String> diveIds) diversOf,
) async {
  if (diverId == null || rows.isEmpty) return rows;
  final dives = {
    for (final r in rows) ...r.row.owners.idsOf(MediaOwnerKind.dive),
  };
  if (dives.isEmpty) return rows;
  final divers = await diversOf(dives);
  bool isTheirs(CrossAlbumRow r) {
    final on = r.row.owners.idsOf(MediaOwnerKind.dive);
    return on.isNotEmpty &&
        on.every((d) => divers[d] != null && divers[d] != diverId);
  }

  return [
    for (final r in rows)
      if (!isTheirs(r)) r,
  ];
}

/// A copy of a photo, and the row that keeps it. With [keeperMoves] the
/// keeper then takes the copy's place in its album.
typedef CrossAlbumCopy = ({
  MediaItem missing,
  MediaItem twin,
  bool keeperMoves,
});

/// Copies of one photo held by more than one live album of a NAS (made
/// before #5983, or by a device on an older version), each paired with the
/// row that keeps the photo: the oldest active one, so every device merges
/// the same way and none deletes the row another one kept. Only copies on
/// the same dive are paired: two divers' rows of a shared photo, or a photo
/// the diver put on two dives, stay apart. A group without an active row,
/// or whose files disagree, is left alone. [rows] are rows of active albums
/// only.
///
/// [readable] has the share codes this device can read; null means all. A
/// row loads through the share in its URL, which is not always its own
/// album's. A group with no active row that loads stays as it is: the copy
/// that loads elsewhere must not go. The keeper takes the place of the copy
/// whose share is readable and offers the original where its own does not,
/// and that pair comes first in its group.
List<CrossAlbumCopy> findSynologyCrossAlbumCopies(
  Iterable<MediaItem> rows, {
  Set<String>? readable,
}) {
  final byItem = <String, List<MediaItem>>{};
  for (final row in rows) {
    final item = synologyItemOf(row);
    final dive = row.diveId;
    if (item == null || row.subscriptionId == null || dive == null) continue;
    (byItem['$item|$dive'] ??= []).add(row);
  }
  bool reads(MediaItem row) =>
      readable == null || readable.contains(synologyShareCodeOf(row));
  final pairs = <CrossAlbumCopy>[];
  for (final group in byItem.values) {
    if (group.length < 2) continue;
    if (group.map((r) => r.subscriptionId).toSet().length < 2) continue;
    final active = group.where((r) => !r.isOrphaned).toList()
      ..sort(_oldestFirst);
    if (active.isEmpty) continue;
    final keeper = active.first;
    final copies = [
      for (final copy in group)
        if (copy.id != keeper.id &&
            copy.subscriptionId != keeper.subscriptionId &&
            !_filesDisagree(copy, keeper))
          copy,
    ];
    final places = [
      if (reads(keeper)) keeper,
      for (final copy in active)
        if (copies.contains(copy) && reads(copy) && copy.entryKey != null) copy,
    ];
    if (places.isEmpty) continue;
    final place = places.firstWhere(
      (r) => _offersOriginal(r.url),
      orElse: () => places.first,
    );
    pairs.addAll([
      if (place.id != keeper.id)
        (missing: place, twin: keeper, keeperMoves: true),
      for (final copy in copies)
        if (copy.id != place.id)
          (missing: copy, twin: keeper, keeperMoves: false),
    ]);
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
  return item == synologyItemOf(keeper) && !_filesDisagree(copy, keeper);
}

/// What an album that lists photos other albums lost does about their rows:
/// the ones it takes over, and the ones it only gives a working URL.
class SynologyRestorePlan {
  const SynologyRestorePlan({required this.takeOver, required this.lend});

  /// Rows of items the album holds no row for, keyed by row id.
  final Map<String, ({MediaItem row, ManifestEntry entry})> takeOver;

  /// Rows of items the album already shows on another dive, such as another
  /// diver's: the album has one row per photo, so these keep their owner
  /// and take the album's URL.
  final List<({MediaItem row, ManifestEntry entry})> lend;
}

/// The rows of [others] that lost their photo and that the album listing
/// [entries] can bring back, whichever diver's dive they are on. [own] are
/// the album's rows as they are now.
///
/// A row lost its photo when it is marked missing, when it shows it through
/// another album's share that cannot be read here, or when its album is
/// deleted and no album in [activeCodes] (their share codes) stands for its
/// URL. A row on a dive that shows the photo already is left alone.
SynologyRestorePlan planSynologyRestores({
  required List<ManifestEntry> entries,
  required List<MediaItem> own,
  required List<CrossAlbumRow> others,
  required Set<String> activeCodes,
}) {
  final byItem = {for (final e in entries) ?synologyNasItemIdentity(e.url): e};
  final held = <String>{for (final m in own) ?synologyItemOf(m)};
  final heldKeys = {for (final m in own) ?m.entryKey};
  bool lost(CrossAlbumRow c) => switch (c.owner) {
    CrossAlbumOwner.unknown => false,
    CrossAlbumOwner.cutOff => true,
    CrossAlbumOwner.gone =>
      c.row.isOrphaned || !activeCodes.contains(synologyShareCodeOf(c.row)),
    _ => c.row.isOrphaned,
  };
  // Where each item can be seen: a dive never gets the photo twice.
  final shown = <String>{
    for (final m in [
      for (final m in own)
        if (!m.isOrphaned) m,
      for (final o in others)
        if (!lost(o)) o.row,
    ])
      for (final dive in m.owners.idsOf(MediaOwnerKind.dive))
        '${synologyItemOf(m)}|$dive',
  };
  final takeOver = <String, ({MediaItem row, ManifestEntry entry})>{};
  final lend = <({MediaItem row, ManifestEntry entry})>[];
  final candidates = others.where(lost).toList()
    ..sort((a, b) => _activeThenOldest(a.row, b.row));
  for (final (:row, owner: _) in candidates) {
    final item = synologyItemOf(row);
    final entry = byItem[item];
    if (item == null || entry == null) continue;
    if (synologyEntryDisagrees(row, entry)) continue;
    final dives = row.owners.idsOf(MediaOwnerKind.dive);
    if (dives.any((d) => shown.contains('$item|$d'))) continue;
    if (held.contains(item) || heldKeys.contains(entry.entryKey)) {
      if (dives.isEmpty) continue;
      lend.add((row: row, entry: entry));
    } else {
      takeOver[row.id] = (row: row, entry: entry);
      held.add(item);
    }
    shown.addAll([for (final d in dives) '$item|$d']);
  }
  return SynologyRestorePlan(takeOver: takeOver, lend: lend);
}

/// The share code of the album whose URL [row] carries.
String? synologyShareCodeOf(MediaItem row) {
  final url = row.url;
  final uri = url == null ? null : Uri.tryParse(url);
  return uri == null ? null : SynologyShareLink.tryParseApiUri(uri)?.code;
}

/// Moves the rows of [takeOver] under [subscriptionId], each with the key
/// and URL of the entry it now stands for (the old album's URL may name a
/// share that no longer exists), and clears a missing mark, guarded on the
/// verification stamp read with the row. The dive link and everything the
/// user added stay. Returns how many rows moved.
///
/// The capture time stays the row's: the poll that finds it corrected also
/// checks which dive it belongs on, and only a time that still differs
/// tells it to.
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
    await showSynologyEntry(
      mediaRepo,
      row.copyWith(entryKey: entry.entryKey),
      entry,
    );
  }
  return takeOver.length;
}

/// Undoes [takeOverSynologyRows] for [rows], as they were before it: each
/// goes back to its album, entry key and URL, and is missing again if it was.
/// Everything the user added since stays.
///
/// Only rows [subscriptionId] still holds go back: one that moved on is
/// another album's by now. Nor does one whose old place was filled since,
/// which the (subscription, entry key) index allows once.
Future<void> returnSynologyRows(
  MediaRepository mediaRepo,
  List<MediaItem> rows,
  String subscriptionId,
) async {
  if (rows.isEmpty) return;
  final current = {
    for (final m in await mediaRepo.getMediaByIds([for (final r in rows) r.id]))
      if (m.subscriptionId == subscriptionId) m.id: m,
  };
  final byAlbum = <String?, List<MediaItem>>{};
  for (final row in rows) {
    if (row.entryKey == null || !current.containsKey(row.id)) continue;
    (byAlbum[row.subscriptionId] ??= []).add(row);
  }
  for (final MapEntry(key: album, value: theirs) in byAlbum.entries) {
    final filled = {
      if (album != null)
        for (final m in await mediaRepo.getAllBySubscription(album)) m.entryKey,
    };
    final returning = [
      for (final row in theirs)
        if (!filled.contains(row.entryKey)) row,
    ];
    await mediaRepo.adoptManifestEntries({
      for (final row in returning) row.id: row.entryKey!,
    }, album);
    for (final row in returning) {
      final now = current[row.id]!;
      await mediaRepo.updateManifestFields(
        now,
        now.copyWith(
          url: row.url,
          width: row.width,
          height: row.height,
          durationSeconds: row.durationSeconds,
        ),
      );
      if (row.isOrphaned) await mediaRepo.markOrphaned(row.id, true);
    }
  }
}

/// Points [row] at the file [entry] names and clears its missing mark,
/// leaving its album, entry key and capture time alone.
Future<void> showSynologyEntry(
  MediaRepository mediaRepo,
  MediaItem row,
  ManifestEntry entry,
) async {
  await mediaRepo.updateManifestFields(
    row,
    row.copyWith(
      url: entry.url,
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

int _activeThenOldest(MediaItem a, MediaItem b) {
  if (a.isOrphaned != b.isOrphaned) return a.isOrphaned ? 1 : -1;
  return _oldestFirst(a, b);
}

int _oldestFirst(MediaItem a, MediaItem b) {
  final byAge = a.createdAt.compareTo(b.createdAt);
  return byAge != 0 ? byAge : a.id.compareTo(b.id);
}

/// [synologyEntryDisagrees] for two rows of one item.
bool _filesDisagree(MediaItem a, MediaItem b) =>
    !_sameFileKey(a.entryKey, b.entryKey) &&
    manifestFilesDisagree(
      (name: a.originalFilename, width: a.width, height: a.height),
      (name: b.originalFilename, width: b.width, height: b.height),
    );
