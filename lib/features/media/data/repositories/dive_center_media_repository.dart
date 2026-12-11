import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_row_mapper.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart'
    as domain;

/// A dive center's own photos (issue #1744): media linked to the center
/// (issue #5272). Kept apart from `MediaRepository`,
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
              _ownedBy(centerId) & t.fileType.isNotIn(kNonBrowsableFileTypes),
        )
        ..orderBy([
          (t) => OrderingTerm.asc(t.takenAt),
          (t) => OrderingTerm.asc(t.id),
        ]);
      return await withOwners(_db, [
        for (final row in await query.get()) mediaItemFromRow(row),
      ]);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get media for dive center: $centerId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Expression<bool> _ownedBy(String centerId) =>
      MediaOwnerLinkRepository.ownedBy(
        _db,
        MediaOwnerKind.diveCenter,
        centerId,
      );

  /// Gallery rows linked to [centerId], carrying only what gallery dedupe
  /// reads, so the picker can mark the photos the center already has.
  Future<List<domain.MediaItem>> getGalleryLinksForDiveCenter(
    String centerId,
  ) => _logged('gallery links', centerId, () async {
    final m = _db.media;
    final query = _db.selectOnly(m)
      ..addColumns(galleryLinkColumns(m))
      ..where(_ownedBy(centerId) & m.platformAssetId.isNotNull());
    return withOwners(_db, [
      for (final row in await query.get()) galleryLinkFromRow(row, m),
    ]);
  });

  /// Local file paths already linked to [centerId], the file picker's
  /// dedupe key (gallery dedupe cannot see a desktop file).
  Future<Set<String>> getLinkedLocalPathsForDiveCenter(String centerId) =>
      _logged('linked local paths', centerId, () async {
        final m = _db.media;
        final query = _db.selectOnly(m)
          ..addColumns([m.localPath])
          ..where(_ownedBy(centerId) & m.localPath.isNotNull());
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
        ..where(
          MediaOwnerLinkRepository.ownedByAny(
            _db,
            MediaOwnerKind.diveCenter,
            centerIds,
          ),
        );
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

  /// Splits [mediaIds] for the unlink from [centerId]: rows another record
  /// still links keep their row with only that center link removed; the
  /// rest leave the library. A row no longer on the center (moved since, by
  /// sync say) is neither unlinked nor deleted.
  Future<({List<String> deletable, List<String> keptIds})>
  partitionForDiveCenterUnlink(
    List<String> mediaIds, {
    required String centerId,
  }) async {
    final owner = MediaOwnerRef(MediaOwnerKind.diveCenter, centerId);
    final owners = await MediaOwnerLinkRepository(
      db: _db,
    ).ownersOfMany(mediaIds);
    final onCenter = [
      for (final id in mediaIds.toSet())
        if (owners[id]?.has(owner) ?? false) id,
    ];
    return MediaRepository().partitionForOwnerUnlink(onCenter, owner);
  }

  /// Splits a dying center's media: `doomed` rows die with the center,
  /// `unlinkIds` survive on another record or kept in the library (issue
  /// #5122). Counterpart of `MediaRepository.partitionMediaForSiteDeletion`.
  Future<({List<domain.MediaItem> doomed, List<String> unlinkIds})>
  partitionMediaForDiveCenterDeletion(List<String> centerIds) =>
      MediaRepository().partitionForOwnerDeletion(
        MediaOwnerKind.diveCenter,
        centerIds,
      );
}
