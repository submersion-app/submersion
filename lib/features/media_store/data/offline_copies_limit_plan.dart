import 'package:submersion/features/media_store/data/offline_copy_candidates.dart';

/// Which items the storage limit keeps (issue #5443, the diver's follow-up).
class OfflineCopiesLimitPlan {
  const OfflineCopiesLimitPlan({
    required this.within,
    required this.complete,
    required this.reached,
    required this.keptBackTo,
    required this.outside,
  });

  /// Hashes within the limit: kept, or fetched when missing.
  final Set<String> within;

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
}

/// Walks [ranked] (every hash a copy may stay for, newest first) adding each
/// item's size, and stops at the first that does not fit within [limit]:
/// strictly the newest, never an older item that happens to be smaller.
///
/// An item counts by its kept copy's bytes ([keptSizes]), or, when it will
/// be downloaded ([needsFetch]), by the size the rows record and else the
/// store's answer ([sizeOf]). A hash neither kept nor wanted takes no room.
Future<OfflineCopiesLimitPlan> planOfflineCopiesLimit({
  required int limit,
  required List<({String hash, DateTime at})> ranked,
  required List<KeepCandidate> wanted,
  required Map<String, int> keptSizes,
  required bool Function(KeepCandidate candidate) needsFetch,
  required Future<int?> Function(KeepCandidate candidate) sizeOf,
}) async {
  final wantedByHash = {for (final c in wanted) c.contentHash: c};
  final within = <String>{};
  var total = 0;
  var complete = true;
  var reached = false;
  DateTime? keptBackTo;
  for (final item in ranked) {
    final candidate = wantedByHash[item.hash];
    final kept = keptSizes[item.hash];
    if (candidate == null && kept == null) continue;
    final int? bytes;
    if (candidate != null && needsFetch(candidate)) {
      bytes = candidate.sizeBytes ?? await sizeOf(candidate);
    } else {
      bytes = kept;
    }
    if (bytes == null) {
      complete = false;
      break;
    }
    if (total + bytes > limit) {
      reached = true;
      break;
    }
    total += bytes;
    within.add(item.hash);
    keptBackTo = item.at;
  }
  return OfflineCopiesLimitPlan(
    within: within,
    complete: complete,
    reached: reached,
    keptBackTo: reached ? keptBackTo : null,
    outside: wantedByHash.keys.where((hash) => !within.contains(hash)).length,
  );
}
