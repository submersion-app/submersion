import 'package:submersion/features/media/data/services/manifest_entry_rekey.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

/// A row an earlier poll marked missing, and the active row the share lists
/// the same item under now (issue #5404).
typedef ManifestDuplicate = ({MediaItem missing, MediaItem twin});

/// The rows of one subscription that earlier polls duplicated: before #5208
/// a corrected capture time listed a Synology photo under a new key, and
/// the poll added a new row and marked the old one missing.
///
/// Only one to one, as the re-keying of #5208: an item with exactly one
/// missing row and exactly one active row. Anything else (two active rows,
/// two missing ones, a row with no item id) is left as it is, and so is a
/// pair whose file name or pixel size disagree, as the re-keying leaves it.
List<ManifestDuplicate> findManifestDuplicates(Iterable<MediaItem> rows) {
  final byItem = <String, List<MediaItem>>{};
  for (final row in rows) {
    final url = row.url;
    final identity = url == null ? null : manifestItemIdentity(url);
    if (identity == null) continue;
    (byItem[identity] ??= []).add(row);
  }
  final pairs = <ManifestDuplicate>[];
  for (final group in byItem.values) {
    if (group.length != 2) continue;
    final missing = group.where((r) => r.isOrphaned).toList();
    final active = group.where((r) => !r.isOrphaned).toList();
    if (missing.length != 1 || active.length != 1) continue;
    if (_filesDisagree(missing.single, active.single)) continue;
    pairs.add((missing: missing.single, twin: active.single));
  }
  return pairs;
}

/// Whether [missing] and [twin], read again now, are still the pair the
/// poll found in [subscriptionId]: both rows of that subscription, naming
/// the same item, with no file name or pixel size that disagree. A merge carries nothing between rows that stopped being
/// one item's two rows since the poll read them.
bool stillManifestDuplicate(
  MediaItem missing,
  MediaItem twin, {
  required String? subscriptionId,
}) {
  if (missing.subscriptionId != subscriptionId ||
      twin.subscriptionId != subscriptionId) {
    return false;
  }
  String? itemOf(MediaItem row) {
    final url = row.url;
    return url == null ? null : manifestItemIdentity(url);
  }

  final item = itemOf(missing);
  return item != null && item == itemOf(twin) && !_filesDisagree(missing, twin);
}

bool _filesDisagree(MediaItem a, MediaItem b) => manifestFilesDisagree(
  (name: a.originalFilename, width: a.width, height: a.height),
  (name: b.originalFilename, width: b.width, height: b.height),
);
