import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/repositories/media_parent_cascade.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/media_deletion_coordinator.dart';

/// What deleting trips does to the photos on the trips themselves (issue
/// #1746), through the shared media cascade: a photo with no other link
/// dies with its trip (the media row only; the original file is never
/// touched), and one a site or gear still links, or one the diver kept in
/// the library, survives with its trip link cleared, stamped and pending.

const _log = LoggerService('tripMediaCascade');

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

/// How many photos deleting [tripIds] together would remove: the rows on
/// them with no other link and not kept in the library. A side trip's own
/// photos move to its parent instead, so they count only when the parent
/// goes too.
Future<int> countTripOnlyMedia(AppDatabase db, List<String> tripIds) async {
  if (tripIds.isEmpty) return 0;
  final ids = tripIds.toSet().toList();
  final marks = List.filled(ids.length, '?').join(', ');
  final row = await db
      .customSelect(
        'SELECT COUNT(*) AS n FROM media m '
        'WHERE m.trip_id IN ($marks) '
        'AND m.dive_id IS NULL AND m.site_id IS NULL '
        'AND m.equipment_id IS NULL AND m.retain_in_library = 0 '
        'AND NOT EXISTS (SELECT 1 FROM trips c JOIN trips p '
        'ON p.id = c.parent_trip_id WHERE c.id = m.trip_id '
        'AND p.parent_trip_id IS NULL AND p.id <> c.id '
        'AND p.id NOT IN ($marks))',
        variables: [
          for (final id in [...ids, ...ids]) Variable.withString(id),
        ],
      )
      .getSingle();
  return row.read<int>('n');
}
