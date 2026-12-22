import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/repositories/media_row_mapper.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart'
    as domain;

/// A dive center's own photos (issue #1744): media whose
/// `dive_center_id` names the center. Kept apart from `MediaRepository`,
/// which already carries the dive, site and gear reads; the link and unlink
/// writes live there, beside their site and gear twins.
///
/// A center photo is a link, never a copy: the row points at the original
/// (a gallery asset, a linked file or a URL) and nothing here touches it.
class DiveCenterMediaRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final _log = LoggerService.forClass(DiveCenterMediaRepository);

  /// The center's photos and videos, oldest first. Documents and
  /// signatures are left out: the center's Documents card holds papers.
  /// Id breaks ties, so the order is the same on every device.
  Future<List<domain.MediaItem>> getMediaForDiveCenter(String centerId) async {
    try {
      final query = _db.select(_db.media)
        ..where(
          (t) =>
              t.diveCenterId.equals(centerId) &
              t.fileType.isNotIn(kNonBrowsableFileTypes),
        )
        ..orderBy([
          (t) => OrderingTerm.asc(t.takenAt),
          (t) => OrderingTerm.asc(t.id),
        ]);
      return (await query.get()).map(mediaItemFromRow).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get media for dive center: $centerId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Gallery rows linked to [centerId], carrying only what gallery dedupe
  /// reads, so the picker can mark the photos the center already has.
  Future<List<domain.MediaItem>> getGalleryLinksForDiveCenter(
    String centerId,
  ) => _logged('gallery links', centerId, () async {
    final m = _db.media;
    final query = _db.selectOnly(m)
      ..addColumns(galleryLinkColumns(m))
      ..where(m.diveCenterId.equals(centerId) & m.platformAssetId.isNotNull());
    return [for (final row in await query.get()) galleryLinkFromRow(row, m)];
  });

  /// Local file paths already linked to [centerId], the file picker's
  /// dedupe key (gallery dedupe cannot see a desktop file).
  Future<Set<String>> getLinkedLocalPathsForDiveCenter(String centerId) =>
      _logged('linked local paths', centerId, () async {
        final m = _db.media;
        final query = _db.selectOnly(m)
          ..addColumns([m.localPath])
          ..where(m.diveCenterId.equals(centerId) & m.localPath.isNotNull());
        return {for (final row in await query.get()) row.read(m.localPath)!};
      });

  /// How many media rows link to any of [centerIds]: what a delete of
  /// them unlinks, for its confirmation.
  Future<int> countForDiveCenters(List<String> centerIds) async {
    if (centerIds.isEmpty) return 0;
    return _logged('photo count', centerIds.join(', '), () async {
      final count = _db.media.id.count();
      final query = _db.selectOnly(_db.media)
        ..addColumns([count])
        ..where(_db.media.diveCenterId.isIn(centerIds));
      return await query.map((row) => row.read(count)).getSingle() ?? 0;
    });
  }

  /// [read], with a failure logged and rethrown.
  Future<T> _logged<T>(
    String what,
    String centers,
    Future<T> Function() read,
  ) async {
    try {
      return await read();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to read the $what of dive center $centers',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Splits [mediaIds] for the center unlink: rows a dive, site or piece
  /// of gear still references keep their row with only the center link
  /// cleared; the rest leave the library. Counterpart of
  /// `MediaRepository.partitionForSiteUnlink`.
  ///
  /// With [centerId], only rows still that center's are taken: one moved
  /// to another center since (by sync, say) is neither unlinked nor
  /// deleted.
  Future<({List<String> deletable, List<String> keptIds})>
  partitionForDiveCenterUnlink(
    List<String> mediaIds, {
    String? centerId,
  }) async {
    if (mediaIds.isEmpty) {
      return (deletable: const <String>[], keptIds: const <String>[]);
    }
    final rows =
        await (_db.select(_db.media)..where(
              (t) =>
                  t.id.isIn(mediaIds) &
                  (centerId == null
                      ? const Constant(true)
                      : t.diveCenterId.equals(centerId)),
            ))
            .get();
    final deletable = <String>[];
    final keptIds = <String>[];
    for (final row in rows) {
      if (_otherLink(row)) {
        keptIds.add(row.id);
      } else {
        deletable.add(row.id);
      }
    }
    return (deletable: deletable, keptIds: keptIds);
  }

  /// Splits a dying center's media: `doomed` rows die with the center
  /// (full items, because the blob-delete intent needs the content hash,
  /// filename and type), `unlinkIds` survive with the center link cleared.
  /// A row the diver kept in the library (issue #5122) survives too.
  /// Counterpart of `MediaRepository.partitionMediaForSiteDeletion`.
  Future<({List<domain.MediaItem> doomed, List<String> unlinkIds})>
  partitionMediaForDiveCenterDeletion(List<String> centerIds) async {
    if (centerIds.isEmpty) {
      return (doomed: const <domain.MediaItem>[], unlinkIds: const <String>[]);
    }
    final rows = await (_db.select(
      _db.media,
    )..where((t) => t.diveCenterId.isIn(centerIds))).get();
    final doomed = <domain.MediaItem>[];
    final unlinkIds = <String>[];
    for (final row in rows) {
      if (row.retainInLibrary || _otherLink(row)) {
        unlinkIds.add(row.id);
      } else {
        doomed.add(mediaItemFromRow(row));
      }
    }
    return (doomed: doomed, unlinkIds: unlinkIds);
  }

  /// A link besides the center's: a dive, site, gear item, or the trip the
  /// photo is on itself (issue #1746).
  static bool _otherLink(MediaData row) =>
      row.diveId != null ||
      row.siteId != null ||
      row.equipmentId != null ||
      row.tripId != null;
}
