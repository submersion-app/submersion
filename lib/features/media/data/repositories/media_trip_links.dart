import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

/// Writes to a photo's home on a trip itself (issue #1746). Kept out of
/// `media_repository.dart`, which is past the file size limit.

/// Moves each photo in [diveByMediaId] from its trip to its dive: linking
/// the dive drops the trip links (a photo is on a dive or on a trip, never
/// both). Only a photo still on a trip and on no dive moves, so one changed
/// meanwhile (unlinked, or moved by a peer) keeps its new state.
Future<void> moveTripMediaToDive(
  AppDatabase db,
  SyncRepository sync,
  Map<String, String> diveByMediaId,
) async {
  if (diveByMediaId.isEmpty) return;
  final links = MediaOwnerLinkRepository(db: db, syncRepository: sync);
  await db.transaction(() async {
    final owners = await links.ownersOfMany(diveByMediaId.keys);
    for (final MapEntry(key: id, value: diveId) in diveByMediaId.entries) {
      final current = owners[id] ?? MediaOwners.none;
      final onTripOnly =
          current.idsOf(MediaOwnerKind.trip).isNotEmpty &&
          current.idsOf(MediaOwnerKind.dive).isEmpty;
      if (!onTripOnly) continue;
      await links.link(
        id,
        MediaOwnerRef(MediaOwnerKind.dive, diveId),
        notify: false,
      );
    }
  });
  SyncEventBus.notifyLocalChange();
}
