part of 'media_library_repository.dart';

/// The library map's rows as positions only (issue #6086).
extension MediaLibraryMapPlacements on MediaLibraryRepository {
  /// What [MediaLibraryRepository.getMapPoints] places, without the media
  /// entities: the same rows (the library's scope for [diverId], photos and
  /// videos), each resolved by the same [resolveMediaPlacement], so an item
  /// sits at the same spot on any map that reads this. Rows with no usable
  /// position come back as unplaced.
  ///
  /// Every dive link of those rows is read in one query, so a reader can
  /// keep the items on the dives it has in scope.
  Future<MediaMapPlacements> getMapPlacements({
    required String? diverId,
  }) async {
    try {
      final m = _db.media;
      final d = _db.dives;
      final s = _db.diveSites;
      final attached = _db.alias(_db.diveSites, 'attached_site');
      final query =
          _db.selectOnly(m).join([
              leftOuterJoin(
                d,
                MediaOwnerLinkRepository.joinsFirstOwner(
                  d,
                  MediaOwnerKind.dive,
                ),
                useColumns: false,
              ),
              leftOuterJoin(s, s.id.equalsExp(d.siteId), useColumns: false),
              leftOuterJoin(
                attached,
                MediaOwnerLinkRepository.joinsFirstOwner(
                  attached,
                  MediaOwnerKind.site,
                ),
                useColumns: false,
              ),
            ])
            ..addColumns([
              m.id,
              m.takenAt,
              m.latitude,
              m.longitude,
              d.entryLatitude,
              d.entryLongitude,
              s.latitude,
              s.longitude,
              attached.latitude,
              attached.longitude,
            ])
            ..where(_baseWhere(diverId, MediaLibraryFilter.none) & _mappable);
      final rows = await query.get();

      final links = _db.mediaOwnerLinks;
      final linkRows =
          await (_db.selectOnly(links)
                ..addColumns([links.mediaId, links.diveId])
                ..where(links.diveId.isNotNull()))
              .get();
      final divesOf = <String, Set<String>>{};
      for (final row in linkRows) {
        final mediaId = row.read<String>(links.mediaId);
        final diveId = row.read<String>(links.diveId);
        if (mediaId == null || diveId == null) continue;
        (divesOf[mediaId] ??= {}).add(diveId);
      }

      final placed = <MediaMapPlacement>[];
      final unplaced = <Set<String>>[];
      for (final row in rows) {
        final id = row.read<String>(m.id)!;
        final dives = divesOf[id] ?? const <String>{};
        final resolved = resolveMediaPlacement(
          ownLatitude: row.read(m.latitude),
          ownLongitude: row.read(m.longitude),
          diveEntryLatitude: row.read(d.entryLatitude),
          diveEntryLongitude: row.read(d.entryLongitude),
          diveSiteLatitude: row.read(s.latitude),
          diveSiteLongitude: row.read(s.longitude),
          attachedSiteLatitude: row.read(attached.latitude),
          attachedSiteLongitude: row.read(attached.longitude),
        );
        if (resolved == null) {
          unplaced.add(dives);
          continue;
        }
        final takenAt = row.read<int>(m.takenAt);
        placed.add(
          MediaMapPlacement(
            id: id,
            takenAt: takenAt == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(takenAt, isUtc: true),
            point: resolved.point,
            diveIds: dives,
          ),
        );
      }
      return MediaMapPlacements(placed, unplaced);
    } catch (e, stackTrace) {
      MediaLibraryRepository._log.error(
        'Failed to get media map placements',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}
