import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

/// The logbook's videos from Synology shared albums, which their server has
/// in two versions (issue #6158).
class SharedAlbumVideoRepository {
  AppDatabase get _db => DatabaseService.instance.database;

  /// Whether there is any, its album subscribed to still or not.
  Future<bool> any() async {
    final media = _db.media;
    final query = _db.selectOnly(media)
      ..addColumns([media.id])
      ..where(
        media.fileType.equals('video') &
            media.sourceType.equals(MediaSourceType.manifestEntry.name) &
            media.url.like(SynologyShareLink.streamUrlLike),
      )
      ..limit(1);
    return await query.getSingleOrNull() != null;
  }
}
