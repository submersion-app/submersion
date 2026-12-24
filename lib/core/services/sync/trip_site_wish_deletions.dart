import 'package:submersion/core/database/database.dart' show TripSiteWishRow;
import 'package:submersion/core/database/trip_site_wish_identity.dart';
import 'package:submersion/core/services/sync/event_scope_tombstone.dart'
    show tryParseHlc;
import 'package:submersion/core/services/sync/replaced_wish_ids.dart'
    show ReplacedWishIds;
import 'package:submersion/core/services/sync/sync_data_serializer.dart'
    show SyncDeletion;

/// A peer's wish [deletions], read against the wishes [held] here.
///
/// Two devices that wished for one site while apart hold it under two ids
/// until they meet, and a tombstone carries only an id. A removal therefore
/// logs the wish's shared id ([tripSiteWishId]) next to the row's own, and a
/// tombstone for either one is a removal of the wish:
///
/// - A held wish changed after the removal stays, with no conflict to
///   resolve, so a tick made elsewhere outlives it.
/// - Any other held wish goes under both its own id and the shared one. The
///   first ends the copy in this device's log, the second tells every other
///   device, also when the peer is too old to log it itself.
///
/// An older version logs its own row's id alone. When that copy was replaced
/// here by another one, [replaced] names the shared id of the wish it stood
/// for ([ReplacedWishIds]), and the removal is one of the wish as well.
///
/// Clocks alone decide, for a wish still waiting to be published ([pending])
/// too: its clock is what the other devices will judge it by. Without two
/// clocks to compare, a pending wish stays. Every other tombstone is answered
/// as it came: for a wish not held here, one the payload contradicts
/// ([contradicted]), or one with no clock.
List<SyncDeletion> wishDeletionsByPair(
  List<SyncDeletion> deletions, {
  required Iterable<TripSiteWishRow> held,
  required Set<String> pending,
  required Set<String> contradicted,
  required Map<String, String> replaced,
}) {
  final heldById = <String, TripSiteWishRow>{};
  for (final row in held) {
    heldById[row.id] = row;
    heldById[tripSiteWishId(row.tripId, row.siteId)] = row;
  }
  final result = <String, SyncDeletion>{};
  void add(String id, SyncDeletion deletion) {
    final other = tryParseHlc(result[id]?.hlc);
    final clock = tryParseHlc(deletion.hlc);
    if (other != null && (clock == null || clock.compareTo(other) <= 0)) return;
    result[id] = SyncDeletion(
      id: id,
      deletedAt: deletion.deletedAt,
      hlc: deletion.hlc,
    );
  }

  for (final deletion in deletions) {
    final row = heldById[deletion.id] ?? heldById[replaced[deletion.id]];
    final rowClock = tryParseHlc(row?.hlc);
    final clock = tryParseHlc(deletion.hlc);
    if (row == null || contradicted.contains(deletion.id)) {
      add(deletion.id, deletion);
      continue;
    }
    if (!heldById.containsKey(deletion.id)) {
      // Kept for the devices that do hold the replaced copy.
      add(deletion.id, deletion);
      if (rowClock == null || clock == null) continue;
    }
    if (rowClock == null || clock == null) {
      if (!pending.contains(row.id)) add(deletion.id, deletion);
      continue;
    }
    if (rowClock.compareTo(clock) > 0) continue;
    add(row.id, deletion);
    add(tripSiteWishId(row.tripId, row.siteId), deletion);
  }
  return result.values.toList();
}

/// The shared id of a peer's wish [record], or null when the record already
/// has it or does not name its pair.
String? sharedIdOfOtherWish(Map<String, dynamic> record) {
  final (tripId, siteId) = (record['tripId'], record['siteId']);
  if (tripId is! String || siteId is! String) return null;
  final id = tripSiteWishId(tripId, siteId);
  return id == record['id'] ? null : id;
}
