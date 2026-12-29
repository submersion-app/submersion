import 'dart:convert';

import 'package:submersion/features/agent_access/data/documents/document_dates.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

/// The agent-facing view of a media item, without its bytes, its URL or
/// its file paths.
///
/// A whitelist, because a signature row carries its image bytes in
/// [MediaItem.imageData], a private feed's item URL can carry an access
/// token, and a path names the diver's own disk layout. Nothing an agent
/// does needs any of them.
Map<String, Object?> mediaDocument(MediaItem m) {
  return {
    'id': m.id,
    // Every record the photo is on, in link order (issue #5272); the
    // single ids below are each kind's first.
    'owners': [
      for (final o in m.owners.refs) {'kind': o.kind.storage, 'id': o.id},
    ],
    'dive_id': m.diveId,
    'site_id': m.siteId,
    'equipment_id': m.equipmentId,
    'dive_center_id': m.diveCenterId,
    'observation_id': m.observationId,
    // The trip a photo belongs to itself, with no dive (issue #1746).
    'trip_id': m.tripId,
    'source_type': m.sourceType.name,
    'media_type': m.mediaType.name,
    'original_filename': m.originalFilename,
    // Already a wall clock; toUtc only matters to a row with no taken_at, which
    // the mapper fills from a local now.
    'captured_time': wallClock(m.takenAt.toUtc()),
    'latitude': m.latitude,
    'longitude': m.longitude,
    'width_px': m.width,
    'height_px': m.height,
    'duration_s': m.durationSeconds,
    'caption': m.caption,
    'is_favorite': m.isFavorite,
    'is_orphaned': m.isOrphaned,
    'signer_id': m.signerId,
    'signer_name': m.signerName,
    'manual_elapsed_s': m.manualElapsedSeconds,
    'color_adjustment': m.colorAdjustment == null
        ? null
        : jsonDecode(m.colorAdjustment!.toJsonString()),
    'attachment_category': m.siteCategory?.name,
    'attachment_display_size': m.displaySizeOverride?.name,
  };
}
