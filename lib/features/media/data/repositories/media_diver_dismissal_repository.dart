import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/media/domain/entities/diver_dismissal.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';

/// Found divers the diver asked not to be asked about: the
/// `media_diver_dismissals` table (v458, issue #5887). Rows are written
/// once and never edited; they go with their photo.
class MediaDiverDismissalRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  static const Uuid _uuid = Uuid();
  static const String _entityType = 'mediaDiverDismissals';

  /// The dismissals on [mediaId], oldest first.
  Future<List<DiverDismissal>> forMedia(String mediaId) async => [
    for (final row in await _query(mediaId).get()) _read(row),
  ];

  /// The dismissals on [mediaId] as they change.
  Stream<List<DiverDismissal>> watch(String mediaId) => _query(
    mediaId,
  ).watch().map((rows) => [for (final row in rows) _read(row)]);

  /// Records a dismissal of the mark at [box] on [mediaId]. A caller that
  /// writes the same dismissal on several devices gives it one [id].
  Future<DiverDismissal> add(
    String mediaId,
    IdentificationBox box, {
    String? id,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final rowId = id ?? _uuid.v4();
    await _db
        .into(_db.mediaDiverDismissals)
        .insertOnConflictUpdate(
          MediaDiverDismissalsCompanion.insert(
            id: rowId,
            mediaId: mediaId,
            boxX: box.x,
            boxY: box.y,
            boxWidth: box.width,
            boxHeight: box.height,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await _syncRepository.markRecordPending(
      entityType: _entityType,
      recordId: rowId,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();
    return DiverDismissal(id: rowId, mediaId: mediaId, box: box);
  }

  SimpleSelectStatement<$MediaDiverDismissalsTable, MediaDiverDismissal> _query(
    String mediaId,
  ) => _db.select(_db.mediaDiverDismissals)
    ..where((t) => t.mediaId.equals(mediaId))
    ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]);

  static DiverDismissal _read(MediaDiverDismissal row) => DiverDismissal(
    id: row.id,
    mediaId: row.mediaId,
    box: IdentificationBox(
      x: row.boxX,
      y: row.boxY,
      width: row.boxWidth,
      height: row.boxHeight,
    ),
  );
}
