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

/// The item a manifest URL shows, independent of the entry key.
///
/// A Synology Photos share is named by its share and item id: the URL also
/// carries the item's cache key, which changes whenever the file is
/// rewritten (a corrected capture time does that), while the id stays.
/// Any other feed is named by its URL, parsed so two spellings of one URL
/// agree.
String manifestItemIdentity(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return url;
  final id = SynologyShareLink.itemIdOf(uri);
  final link = id == null ? null : SynologyShareLink.tryParseApiUri(uri);
  if (link != null) return 'synology|${link.key}|$id';
  return uri.toString();
}

/// Whether [entry] cannot be the item [row] shows although both point at
/// one item: a feed that reuses a URL for another photo (a numbered file
/// name that wrapped around). A corrected capture time changes neither the
/// file name nor the pixel size; a turned photo swaps the two sides.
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
/// A feed's entry key can change while the item stays the same: Synology
/// keys an item on its capture time and file size, a feed without ids on
/// its URL and capture time, so correcting the time gives the item a new
/// key (issue #5205). Without this the old row is marked missing and the
/// item imported a second time, without the species, people, tags and
/// caption recorded on the old row.
///
/// Only one-to-one pairs are taken: where two rows or two entries share an
/// item, nothing tells which belongs to which, and those entries go through
/// the normal import as before. Neither is a pair whose file name or pixel
/// size disagree.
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
    if (url == null || url.isEmpty) continue;
    rowsByItem.putIfAbsent(manifestItemIdentity(url), () => []).add(row);
  }
  if (rowsByItem.isEmpty) {
    return ManifestRekeyPlan(rekeyed: const [], remaining: fresh);
  }
  final entriesByItem = <String, List<ManifestEntry>>{};
  for (final entry in fresh) {
    entriesByItem
        .putIfAbsent(manifestItemIdentity(entry.url), () => [])
        .add(entry);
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
