import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/repositories/media_parent_cascade.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/media_deletion_coordinator.dart';
import 'package:submersion/features/trips/data/side_trip_sql.dart';

/// What deleting trips does to the photos on the trips themselves (issue
/// #1746), through the shared media cascade: a photo with no other link
/// dies with its trip (the media row only; the original file is never
/// touched), and one a site or gear still links, or one the diver kept in
/// the library, survives with its trip link cleared, stamped and pending.

final _log = LoggerService.forClass(MediaCascadePlan);

/// Reads the plan for deleting [tripIds]. Run it inside the deleting
/// transaction, after a dying side trip's photos have moved to its parent
/// (`detachSideTripsForDelete`) and before the trips go: their delete
/// clears `trip_id` with ON DELETE SET NULL and no stamp.
Future<MediaCascadePlan> planTripMediaCascade(
  AppDatabase db,
  List<String> tripIds,
) => planMediaCascade(db, DyingMediaParents(tripIds: tripIds.toSet()));

/// Applies [plan] after the deletion commits, never inside it: the
/// coordinator's queue lives in another database. Failures are logged, not
/// rethrown, as for a diver: the trip is gone and cannot be restored, and a
/// doomed row the delete misses is recoverable (the orphan sweep collects
/// it).
Future<void> applyTripMediaCascade({
  required AppDatabase db,
  required SyncRepository sync,
  required MediaDeletionCoordinator coordinator,
  required MediaCascadePlan plan,
}) async {
  try {
    await unlinkMediaFromDeletedParents(db, sync, plan.survivors);
  } catch (e, stackTrace) {
    _log.error(
      'Deleted a trip, but could not publish the unlinks of its photos',
      error: e,
      stackTrace: stackTrace,
    );
  }

  final List<MediaItem> doomed;
  try {
    doomed = await recheckDoomed(db, plan);
  } catch (e, stackTrace) {
    _log.error(
      'Deleted a trip, but could not read the photos only it held',
      error: e,
      stackTrace: stackTrace,
    );
    return;
  }
  for (var i = 0; i < doomed.length; i += mediaCascadeIdChunk) {
    final end = i + mediaCascadeIdChunk < doomed.length
        ? i + mediaCascadeIdChunk
        : doomed.length;
    final batch = doomed.sublist(i, end);
    try {
      await coordinator.deleteMediaItems(
        batch,
        keepIf: (row) => mediaRowLivesOn(row, plan.parents),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Deleted a trip, but could not delete ${batch.length} of its photos',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }
}

/// How many photos deleting trip [tripId] would remove: the rows on it, or
/// on a side trip that goes with it, with no other link and not kept in the
/// library. A side trip's own photos move to its parent instead, so they
/// are not counted when [tripId] is a side trip with a parent.
Future<int> countTripOnlyMedia(AppDatabase db, String tripId) async {
  final row = await db
      .customSelect(
        'SELECT COUNT(*) AS n FROM media '
        'WHERE trip_id = ?1 '
        'AND dive_id IS NULL AND site_id IS NULL AND equipment_id IS NULL '
        'AND retain_in_library = 0 '
        'AND NOT EXISTS (${validParentIdSql('?1')})',
        variables: [Variable.withString(tripId)],
      )
      .getSingle();
  return row.read<int>('n');
}
