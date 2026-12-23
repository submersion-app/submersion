import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:drift/drift.dart';

import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/local_cache_database_service.dart';
import 'package:submersion/features/species_id/domain/entities/diver_check.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/services/diver_rules.dart';

/// Each photo's check for divers and the divers it found, on this device
/// only (issue #5887).
class DiverMarkRepository {
  DiverMarkRepository({LocalCacheDatabase? database}) : _database = database;

  final LocalCacheDatabase? _database;

  LocalCacheDatabase get _db =>
      _database ?? LocalCacheDatabaseService.instance.database;

  /// The photo's check, or null when it was never checked here.
  Future<DiverCheck?> checkFor(String mediaId) async {
    final check = await (_db.select(
      _db.diverChecks,
    )..where((r) => r.mediaId.equals(mediaId))).getSingleOrNull();
    if (check == null) return null;
    return _read(check, await _marks(mediaId).get());
  }

  /// The `peopleDetector` id each of [mediaIds] was checked with, for
  /// those checked: one query per few hundred ids, so a library of
  /// thousands is read in a few.
  Future<Map<String, String>> detectorIdsFor(Iterable<String> mediaIds) async {
    final ids = mediaIds.toSet().toList();
    final found = <String, String>{};
    for (var i = 0; i < ids.length; i += diverQueryBatch) {
      final batch = ids.sublist(i, math.min(i + diverQueryBatch, ids.length));
      final rows = await (_db.select(
        _db.diverChecks,
      )..where((r) => r.mediaId.isIn(batch))).get();
      for (final row in rows) {
        found[row.mediaId] = row.peopleDetectorId;
      }
    }
    return found;
  }

  /// Ticks whenever a check or its marks change, from any writer: a
  /// table notice, with no query kept running (whose timer a drift watch
  /// leaves at disposal).
  Stream<void> watchChanges() => _db.tableUpdates(
    TableUpdateQuery.onAllTables([_db.diverChecks, _db.diverMarks]),
  );

  /// Replaces the photo's check with one made by [peopleDetectorId] that
  /// found [marks], keeping the best [maxDiverMarks].
  Future<void> store(
    String mediaId,
    String peopleDetectorId,
    List<DetectedBox> marks,
  ) {
    final kept = marks.sortedBy<num>((m) => -m.score).take(maxDiverMarks);
    return _db.transaction(() async {
      await (_db.delete(
        _db.diverMarks,
      )..where((r) => r.mediaId.equals(mediaId))).go();
      await _db
          .into(_db.diverChecks)
          .insertOnConflictUpdate(
            DiverChecksCompanion.insert(
              mediaId: mediaId,
              peopleDetectorId: peopleDetectorId,
              checkedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
            ),
          );
      await _db.batch((batch) {
        for (final (rank, mark) in kept.indexed) {
          batch.insert(
            _db.diverMarks,
            DiverMarksCompanion.insert(
              id: '$mediaId:$rank',
              mediaId: mediaId,
              rank: rank,
              boxX: mark.box.x,
              boxY: mark.box.y,
              boxWidth: mark.box.width,
              boxHeight: mark.box.height,
              score: mark.score,
            ),
          );
        }
      });
    });
  }

  /// Removes the checks and marks of [mediaIds], and a video's check and
  /// diver tracks (issue #5887), in slices: a sweep can name more ids than
  /// SQLite takes at once.
  Future<void> deleteForMedia(List<String> mediaIds) async {
    for (final slice in mediaIds.slices(_slice)) {
      await _db.transaction(() async {
        await (_db.delete(
          _db.diverMarks,
        )..where((r) => r.mediaId.isIn(slice))).go();
        await (_db.delete(
          _db.diverChecks,
        )..where((r) => r.mediaId.isIn(slice))).go();
        await (_db.delete(
          _db.diverTracks,
        )..where((r) => r.mediaId.isIn(slice))).go();
        await (_db.delete(
          _db.diverVideoChecks,
        )..where((r) => r.mediaId.isIn(slice))).go();
      });
    }
  }

  SimpleSelectStatement<$DiverMarksTable, DiverMarkRow> _marks(
    String mediaId,
  ) => _db.select(_db.diverMarks)
    ..where((r) => r.mediaId.equals(mediaId))
    ..orderBy([(r) => OrderingTerm.asc(r.rank)]);

  static DiverCheck _read(DiverCheckRow check, List<DiverMarkRow> marks) =>
      DiverCheck(
        mediaId: check.mediaId,
        peopleDetectorId: check.peopleDetectorId,
        checkedAt: DateTime.fromMillisecondsSinceEpoch(
          check.checkedAt,
          isUtc: true,
        ),
        marks: [
          for (final m in marks)
            DetectedBox(
              box: IdentificationBox(
                x: m.boxX,
                y: m.boxY,
                width: m.boxWidth,
                height: m.boxHeight,
              ),
              score: m.score,
            ),
        ],
      );

  static const _slice = 500;
}

/// How many ids one query of the diver tables takes: well under SQLite's
/// limit on query variables.
const int diverQueryBatch = 500;
