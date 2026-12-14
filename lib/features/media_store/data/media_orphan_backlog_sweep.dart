import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media_store/data/media_deletion_coordinator.dart';

/// Removes unlinked media rows: originally the one-time backlog left by the
/// old FK SET NULL cascade, now the safety net behind the rule that every
/// row carries a dive or site link from its insert. A row the diver kept
/// with no place (`retain_in_library`, issue #5122) is the one exception and
/// is never swept.
///
/// Runs on every launch rather than once behind a flag. The query is one
/// indexed SELECT that is empty on a healthy library, and a device that has
/// not upgraded yet can still sync an unlinked row in; a per-launch pass
/// removes it the next day instead of never. Rows younger than 24 hours are
/// left alone so an insert racing this query is never caught mid-flight.
///
/// Runs through the repository layer, not a schema migration: tombstones
/// need the live sync clock, and the coordinator's enqueue-before-delete
/// path needs the transfer queue. Every step is idempotent.
class MediaOrphanBacklogSweep {
  MediaOrphanBacklogSweep({
    required MediaRepository mediaRepository,
    required MediaDeletionCoordinator coordinator,
  }) : _mediaRepository = mediaRepository,
       _coordinator = coordinator;

  static const Duration ageGuard = Duration(hours: 24);

  final MediaRepository _mediaRepository;
  final MediaDeletionCoordinator _coordinator;
  final _log = LoggerService.forClass(MediaOrphanBacklogSweep);

  /// Returns the number of rows found to sweep; one that gained an owner
  /// before the delete ran is spared, since the delete judges each row
  /// again in its own transaction. Throws on repository failure so the
  /// caller can log it; the next launch simply runs again.
  Future<int> run({DateTime? now}) async {
    final cutoff = (now ?? DateTime.now()).subtract(ageGuard);
    final ids = await _mediaRepository.getSweepableOrphanIds(olderThan: cutoff);
    if (ids.isNotEmpty) {
      _log.info('Sweeping ${ids.length} unlinked media rows');
      await ChangeLogScope.automatic(
        DatabaseService.instance.databaseOrNull,
        label: ChangeLogLabels.mediaCleanup,
        body: () => _coordinator.deleteMultipleMediaSparing(
          ids,
          // A sync between the read above and the delete can link a row,
          // or name an owner it has not brought yet (issue #5719). The
          // same query, asked again inside the delete, spares every row it
          // no longer returns.
          spared: () async {
            final still = (await _mediaRepository.getSweepableOrphanIds(
              olderThan: cutoff,
            )).toSet();
            return {
              for (final id in ids)
                if (!still.contains(id)) id,
            };
          },
        ),
      );
    }
    return ids.length;
  }
}
