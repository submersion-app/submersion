import 'dart:math' as math;

import 'package:drift/drift.dart';

import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/local_cache_database_service.dart';
import 'package:submersion/features/species_id/data/repositories/diver_mark_repository.dart';
import 'package:submersion/features/species_id/domain/entities/diver_track.dart';
import 'package:submersion/features/species_id/domain/entities/video_diver_check.dart';
import 'package:submersion/features/species_id/domain/services/scanned_ranges_codec.dart';
import 'package:submersion/features/species_id/domain/services/track_path_codec.dart';

/// Each video's check for divers and the diver tracks it followed, on this
/// device only (issue #5887). Removed with the video through
/// `DiverMarkRepository.deleteForMedia`.
class DiverTrackRepository {
  DiverTrackRepository({LocalCacheDatabase? database}) : _database = database;

  final LocalCacheDatabase? _database;

  LocalCacheDatabase get _db =>
      _database ?? LocalCacheDatabaseService.instance.database;

  /// The video's check, or null when it was never checked here.
  Future<VideoDiverCheck?> checkFor(String mediaId) async {
    final row = await (_db.select(
      _db.diverVideoChecks,
    )..where((r) => r.mediaId.equals(mediaId))).getSingleOrNull();
    return row == null ? null : _readCheck(row);
  }

  /// The checks of those of [mediaIds] with one, by media id: one query per
  /// [diverQueryBatch] ids, so a library of thousands is read in a few.
  Future<Map<String, VideoDiverCheck>> checksFor(
    Iterable<String> mediaIds,
  ) async {
    final ids = mediaIds.toSet().toList();
    final found = <String, VideoDiverCheck>{};
    for (var i = 0; i < ids.length; i += diverQueryBatch) {
      final batch = ids.sublist(i, math.min(i + diverQueryBatch, ids.length));
      final rows = await (_db.select(
        _db.diverVideoChecks,
      )..where((r) => r.mediaId.isIn(batch))).get();
      for (final row in rows) {
        found[row.mediaId] = _readCheck(row);
      }
    }
    return found;
  }

  VideoDiverCheck _readCheck(DiverVideoCheckRow row) {
    return VideoDiverCheck(
      mediaId: row.mediaId,
      peopleDetectorId: row.peopleDetectorId,
      trackerVersion: row.trackerVersion,
      durationMs: row.durationMs,
      scanned: decodeScannedRanges(row.scannedRanges),
      checkedAt: DateTime.fromMillisecondsSinceEpoch(
        row.checkedAt,
        isUtc: true,
      ),
    );
  }

  /// The video's diver tracks, earliest first.
  Future<List<DiverTrack>> tracksFor(String mediaId) async {
    final rows =
        await (_db.select(_db.diverTracks)
              ..where((r) => r.mediaId.equals(mediaId))
              ..orderBy([
                (r) => OrderingTerm.asc(r.startMs),
                (r) => OrderingTerm.asc(r.id),
              ]))
            .get();
    return [
      for (final row in rows)
        DiverTrack(
          id: row.id,
          mediaId: row.mediaId,
          startMs: row.startMs,
          endMs: row.endMs,
          score: row.score,
          path: decodeTrackPath(row.startMs, row.trackPath),
          endedInDoubt: row.endedInDoubt,
        ),
    ];
  }

  /// Ticks whenever a video's check or tracks change, from any writer.
  Stream<void> watchChanges() => _db.tableUpdates(
    TableUpdateQuery.onAllTables([_db.diverVideoChecks, _db.diverTracks]),
  );

  /// Stores one chunk of a scan in one transaction: [check] in place of
  /// the video's check, each of [upsert] written over its id, and
  /// [deleteIds] removed (tracks a seam joined into a later one).
  Future<void> storeChunk(
    VideoDiverCheck check, {
    required List<DiverTrack> upsert,
    required List<String> deleteIds,
  }) => _db.transaction(() async {
    if (deleteIds.isNotEmpty) {
      await (_db.delete(
        _db.diverTracks,
      )..where((r) => r.id.isIn(deleteIds))).go();
    }
    await _db
        .into(_db.diverVideoChecks)
        .insertOnConflictUpdate(
          DiverVideoChecksCompanion.insert(
            mediaId: check.mediaId,
            peopleDetectorId: check.peopleDetectorId,
            trackerVersion: check.trackerVersion,
            durationMs: check.durationMs,
            scannedRanges: encodeScannedRanges(check.scanned),
            checkedAt: check.checkedAt.toUtc().millisecondsSinceEpoch,
          ),
        );
    await _db.batch((batch) {
      for (final track in upsert) {
        batch.insert(
          _db.diverTracks,
          DiverTracksCompanion.insert(
            id: track.id,
            mediaId: track.mediaId,
            startMs: track.startMs,
            endMs: track.endMs,
            score: track.score,
            trackPath: encodeTrackPath(track.startMs, track.path),
            endedInDoubt: Value(track.endedInDoubt),
          ),
          mode: InsertMode.insertOrReplace,
        );
      }
    });
  });

  /// Removes the video's check and tracks: it is checked again from the
  /// start.
  Future<void> clear(String mediaId) => _db.transaction(() async {
    await (_db.delete(
      _db.diverTracks,
    )..where((r) => r.mediaId.equals(mediaId))).go();
    await (_db.delete(
      _db.diverVideoChecks,
    )..where((r) => r.mediaId.equals(mediaId))).go();
  });
}
