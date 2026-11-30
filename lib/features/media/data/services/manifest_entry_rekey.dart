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
/// Only a Synology Photos share names its items: share and item id. The URL
/// also carries the item's cache key, which changes whenever the file is
/// rewritten (a corrected capture time does that), while the id stays.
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
  return link == null ? null : 'synology|${link.key}|$id';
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
bool _contradicts(MediaItem row, ManifestEntry entry) {
  final name = row.originalFilename;
  final newName = entry.filename;
  if (name != null &&
      newName != null &&
      name.toLowerCase() != newName.toLowerCase()) {
    return true;
  }
  final (w, h, nw, nh) = (row.width, row.height, entry.width, entry.height);
  if (w == null || h == null || nw == null || nh == null) return false;
  return !((w == nw && h == nh) || (w == nh && h == nw));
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
