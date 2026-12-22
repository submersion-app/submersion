import 'package:submersion/features/media_store/data/offline_copy_candidates.dart';

/// Which items the storage limit keeps (issue #5443, the diver's follow-up).
class OfflineCopiesLimitPlan {
  const OfflineCopiesLimitPlan({
    required this.within,
    required this.keepAsIs,
    required this.complete,
    required this.reached,
    required this.keptBackTo,
    required this.outside,
    this.tooLarge = 0,
  });

  /// Hashes within the limit: kept, or fetched when missing.
  final Set<String> within;

  /// Hashes within the limit only as the copy already kept: the newer object
  /// the store holds (an original for a kept rendition, a newer rendition)
  /// does not fit, or its size is unknown, so it is not fetched.
  final Set<String> keepAsIs;

  /// Every size the walk needed was known. When false the walk stopped at an
  /// unknown size, and nothing past it may be removed this pass.
  final bool complete;

  /// The limit stopped the walk short of the library.
  final bool reached;

  /// When [reached], the date of the oldest item within the limit, or null
  /// when not even the newest fits.
  final DateTime? keptBackTo;

  /// Wanted items outside the limit (or past an unknown size).
  final int outside;

  /// Items larger than the whole limit on their own: skipped, since they can
  /// never fit, and the walk goes on past them.
  final int tooLarge;
}

/// Walks [ranked] (every hash a copy may stay for, newest first) adding each
/// item's size, and stops at the first that does not fit within [limit]:
/// strictly the newest, never an older item that happens to be smaller.
/// An item larger than the whole limit on its own is skipped instead, as it
/// could never fit: one gap, rather than nothing kept at all.
///
/// An item counts by its kept copy's bytes ([keptSizes]), or, when it will
/// be downloaded ([needsFetch]), by the size the rows record and else the
/// store's answer ([sizeOf]), with its kept poster ([keptThumbSizes]), or
/// [posterAllowance] for one still to download, on top. A kept copy whose newer version does not fit
/// stays as it is. A hash neither kept nor wanted takes no room, and nor
/// does one in [takesNoRoom] (a download that failed for good) unless it is
/// kept. With [unknownAsNone] an unknown size counts as nothing and the walk
/// goes on: a lower bound of what the limit removes, for asking first.
Future<OfflineCopiesLimitPlan> planOfflineCopiesLimit({
  required int limit,
  required List<({String hash, DateTime at})> ranked,
  required List<KeepCandidate> wanted,
  required Map<String, int> keptSizes,
  required bool Function(KeepCandidate candidate) needsFetch,
  required Future<int?> Function(KeepCandidate candidate) sizeOf,
  Map<String, int> keptThumbSizes = const {},
  int posterAllowance = 0,
  Set<String>? keptCopies,
  Set<String> takesNoRoom = const {},
  bool unknownAsNone = false,
}) async {
  final copies = keptCopies ?? keptSizes.keys.toSet();
  final wantedByHash = {for (final c in wanted) c.contentHash: c};
  final within = <String>{};
  final keepAsIs = <String>{};
  var total = 0;
  var complete = true;
  var reached = false;
  var tooLarge = 0;
  DateTime? keptBackTo;
  for (final item in ranked) {
    final candidate = wantedByHash[item.hash];
    final kept = keptSizes[item.hash];
    if (candidate == null && kept == null) continue;
    final hasCopy = kept != null && copies.contains(item.hash);
    int? bytes;
    var asIs = false;
    if (candidate != null && takesNoRoom.contains(item.hash)) {
      if (!hasCopy) continue;
      bytes = kept;
      asIs = true;
    } else if (candidate != null && needsFetch(candidate)) {
      var fetch = candidate.sizeBytes ?? await sizeOf(candidate);
      if (fetch == null && unknownAsNone) fetch = 0;
      if (fetch != null) {
        // A poster already kept stays beside the copy fetched; one still to
        // come takes [posterAllowance], so the item counts the same before
        // its download as after it.
        final poster = keptThumbSizes[item.hash];
        fetch += poster ?? (candidate.hasThumb ? posterAllowance : 0);
      }
      if (hasCopy && (fetch == null || total + fetch > limit)) {
        // The copy already kept, which may fit where its newer version
        // does not: it is the item's size, so one that fits alone stops the
        // walk here rather than being skipped as too large.
        bytes = kept;
        asIs = true;
      } else {
        bytes = fetch;
      }
    } else {
      bytes = kept;
    }
    if (bytes == null) {
      complete = false;
      break;
    }
    if (bytes > limit) {
      // Counted only when the store holds it: the page says it plays there.
      if (candidate != null) tooLarge++;
      continue;
    }
    if (total + bytes > limit) {
      reached = true;
      break;
    }
    total += bytes;
    within.add(item.hash);
    if (asIs) keepAsIs.add(item.hash);
    keptBackTo = item.at;
  }
  return OfflineCopiesLimitPlan(
    within: within,
    keepAsIs: keepAsIs,
    complete: complete,
    reached: reached,
    keptBackTo: reached ? keptBackTo : null,
    outside: wantedByHash.keys.where((hash) => !within.contains(hash)).length,
    tooLarge: tooLarge,
  );
}

/// The kept copies outside [plan], and their bytes (posters included): what
/// the tail would remove. A poster left without its copy is not counted.
({int count, int bytes}) copiesOutsideLimit(
  OfflineCopiesLimitPlan plan, {
  required List<({String hash, DateTime at})> ranked,
  required Set<String> keptCopies,
  required Map<String, int> keptSizes,
}) {
  var count = 0;
  var bytes = 0;
  for (final item in ranked) {
    if (!keptCopies.contains(item.hash) || plan.within.contains(item.hash)) {
      continue;
    }
    count++;
    bytes += keptSizes[item.hash] ?? 0;
  }
  return (count: count, bytes: bytes);
}
