import 'package:submersion/features/media/data/parsers/manifest_entry.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

/// Rows of one subscription whose entry came back under a new key, and the
/// entries left over for the normal import.
class ManifestRekeyPlan {
  const ManifestRekeyPlan({required this.rekeyed, required this.remaining});

  /// Each stale row with the entry it now stands for.
  final List<({MediaItem row, ManifestEntry entry})> rekeyed;

  /// Entries no stale row stands for.
  final List<ManifestEntry> remaining;
}

/// The item a manifest URL shows, independent of the entry key, or null
/// when the URL does not name one.
///
/// Only a Synology Photos share names its items: NAS and item id. The URL
/// also carries the item's cache key, which changes whenever the file is
/// rewritten (a corrected capture time does that), while the id stays, and
/// the album's share code. The code is left out: an item has the same id in
/// every album of its NAS, and a row can show its photo through another
/// album's URL (issue #5983), which must still match its own album's entry.
///
/// Any other feed's URL is no identity. A feed without ids keys an entry on
/// URL and capture time, so a new key at the same URL is a corrected time
/// as often as another photo published under a reused URL (a numbered file
/// name that wrapped around), and the feeds send nothing that tells the two
/// apart. Taking it for the same item would hand the old photo's species,
/// people, tags and dive to a different one; a duplicate is visible and can
/// be removed.
String? manifestItemIdentity(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return null;
  final id = SynologyShareLink.itemIdOf(uri);
  final link = id == null ? null : SynologyShareLink.tryParseApiUri(uri);
  return link == null ? null : 'synology|${link.nasKey}|$id';
}

/// The items [entries] name, as [manifestItemIdentity] gives them.
Set<String> listedManifestItems(Iterable<ManifestEntry> entries) => {
  for (final e in entries) ?manifestItemIdentity(e.url),
};

/// Whether [row], found under [entry]'s key, no longer stands for that key:
/// the key now names another item while the row's own item is still in the
/// feed ([listed]) under a key of its own.
///
/// A Synology share appends an item's id to a key two items share, the
/// lowest id keeping the plain key, so a corrected time that joins a group
/// hands the plain key from one item to another. Taken by key, the row
/// would be patched into the other item and its own item imported again.
/// An item re-indexed under a new id keeps the key: its old id is listed
/// nowhere.
bool keyPassedToAnotherItem(
  MediaItem row,
  ManifestEntry entry,
  Set<String> listed,
) {
  final url = row.url;
  final item = url == null ? null : manifestItemIdentity(url);
  return item != null &&
      listed.contains(item) &&
      manifestItemIdentity(entry.url) != item;
}

/// Whether [entry] cannot be the item [row] shows although both name one
/// item: a corrected capture time changes neither the file name nor the
/// pixel size (a turned photo swaps the two sides).
bool _contradicts(MediaItem row, ManifestEntry entry) => manifestFilesDisagree(
  (name: row.originalFilename, width: row.width, height: row.height),
  (name: entry.filename, width: entry.width, height: entry.height),
);

/// What a row or a manifest entry says about its file, as far as known.
typedef ManifestFileFacts = ({String? name, int? width, int? height});

/// Whether [a] and [b] cannot be one file although both name one item: a
/// corrected capture time changes neither the file name (case aside) nor
/// the pixel size (a turned photo swaps the two sides). What either does
/// not know agrees with anything.
bool manifestFilesDisagree(ManifestFileFacts a, ManifestFileFacts b) {
  final (name, otherName) = (a.name, b.name);
  if (name != null &&
      otherName != null &&
      name.toLowerCase() != otherName.toLowerCase()) {
    return true;
  }
  final (w, h, ow, oh) = (a.width, a.height, b.width, b.height);
  if (w == null || h == null || ow == null || oh == null) return false;
  return !((w == ow && h == oh) || (w == oh && h == ow));
}

/// Pairs [stale] rows (rows of the subscription whose key the manifest no
/// longer lists) with [fresh] entries (keys the subscription does not hold)
/// that show the same item.
///
/// A Synology share keys an item on its capture time and file size, so
/// correcting the time gives the item a new key (issue #5205). Without this
/// the old row is marked missing and the item imported a second time,
/// without the species, people, tags and caption recorded on the old row.
///
/// Only items [manifestItemIdentity] names are paired, and only one to one:
/// where two rows or two entries share an item, nothing tells which belongs
/// to which, and those entries go through the normal import as before.
/// Neither is a pair whose file name or pixel size disagree.
ManifestRekeyPlan planManifestRekeys({
  required Iterable<MediaItem> stale,
  required List<ManifestEntry> fresh,
}) {
  if (fresh.isEmpty) {
    return ManifestRekeyPlan(rekeyed: const [], remaining: fresh);
  }
  final rowsByItem = <String, List<MediaItem>>{};
  for (final row in stale) {
    final url = row.url;
    final item = url == null ? null : manifestItemIdentity(url);
    if (item == null) continue;
    rowsByItem.putIfAbsent(item, () => []).add(row);
  }
  if (rowsByItem.isEmpty) {
    return ManifestRekeyPlan(rekeyed: const [], remaining: fresh);
  }
  final entriesByItem = <String, List<ManifestEntry>>{};
  for (final entry in fresh) {
    final item = manifestItemIdentity(entry.url);
    if (item == null) continue;
    entriesByItem.putIfAbsent(item, () => []).add(entry);
  }
  final rekeyed = <({MediaItem row, ManifestEntry entry})>[];
  final taken = <ManifestEntry>{};
  for (final MapEntry(key: item, value: entries) in entriesByItem.entries) {
    final rows = rowsByItem[item];
    if (rows == null || rows.length != 1 || entries.length != 1) continue;
    if (_contradicts(rows.single, entries.single)) continue;
    rekeyed.add((row: rows.single, entry: entries.single));
    taken.add(entries.single);
  }
  return ManifestRekeyPlan(
    rekeyed: rekeyed,
    remaining: [
      for (final e in fresh)
        if (!taken.contains(e)) e,
    ],
  );
}

/// How a subscription's rows meet a fetched manifest: which rows an entry
/// matches by key, which rows go stale, and which of those take a new key.
class ManifestMatch {
  const ManifestMatch({
    required this.present,
    required this.staleIds,
    required this.displaced,
    required this.rekeys,
  });

  /// Rows the manifest still lists under their key, each with its entry.
  final List<({MediaItem row, ManifestEntry entry})> present;

  /// Rows no entry stands for under their key: re-keyed where [rekeys]
  /// pairs them, missing otherwise.
  final Set<String> staleIds;

  /// Stale rows whose key the manifest now gives to another item
  /// ([keyPassedToAnotherItem]). Each holds that key until it gives it up,
  /// and the unique index on (subscription, entry key) that databases
  /// upgraded through v95 carry refuses anything else written under it.
  final List<MediaItem> displaced;

  /// The stale rows paired with the entry they now stand for, and the
  /// entries left for the normal import.
  final ManifestRekeyPlan rekeys;
}

/// Matches [existing] (a subscription's rows) with [entries] (its manifest
/// now): on the entry key, then on the item where the key changed.
///
/// Shared by the poll and by the manifest panel's check for entries a
/// subscription does not hold yet, so the two never disagree on which
/// entries are new.
ManifestMatch matchManifestEntries(
  List<MediaItem> existing,
  List<ManifestEntry> entries,
) {
  final byKey = <String, MediaItem>{
    for (final m in existing)
      if (m.entryKey != null) m.entryKey!: m,
  };
  final listedKeys = {for (final e in entries) e.entryKey};
  final listedItems = listedManifestItems(entries);
  final present = <({MediaItem row, ManifestEntry entry})>[];
  final fresh = <ManifestEntry>[];
  final displaced = <MediaItem>[];
  for (final entry in entries) {
    final row = byKey[entry.entryKey];
    if (row == null) {
      fresh.add(entry);
    } else if (keyPassedToAnotherItem(row, entry, listedItems)) {
      displaced.add(row);
      fresh.add(entry);
    } else {
      present.add((row: row, entry: entry));
    }
  }
  final displacedIds = {for (final m in displaced) m.id};
  final stale = [
    for (final m in existing)
      if (m.entryKey != null &&
          (!listedKeys.contains(m.entryKey) || displacedIds.contains(m.id)))
        m,
  ];
  return ManifestMatch(
    present: present,
    staleIds: {for (final m in stale) m.id},
    displaced: displaced,
    rekeys: planManifestRekeys(stale: stale, fresh: fresh),
  );
}

/// The key a row whose key passed to another item holds until it is
/// re-keyed or marked missing. Unique per row, and listed by no manifest,
/// so a poll cut short after giving the key up finds the row stale and
/// pairs it by item again.
String releasedEntryKey(String rowId) => 'released:$rowId';
