part of 'media_library_repository.dart';

/// The pieces of one library query that every read of it shares.
class _LibraryQueryParts {
  const _LibraryQueryParts({
    required this.dives,
    required this.sites,
    required this.attachedSites,
    required this.equipment,
    required this.diveCenters,
    required this.joins,
    required this.groupKeys,
    required this.where,
    required this.orderBy,
  });

  final $DivesTable dives;
  final $DiveSitesTable sites;

  /// The sites a row is attached to itself, aliased beside its dive's site.
  final $DiveSitesTable attachedSites;
  final $EquipmentTable equipment;
  final $DiveCentersTable diveCenters;
  final List<Join> joins;
  final List<LibraryGroupKey> groupKeys;
  final Expression<bool> where;
  final List<OrderingTerm> orderBy;
}

/// Reads the scrubber index: [parts]' rows in [parts]' order, with only the
/// columns the labels read, so a library of tens of thousands stays one
/// light query.
Future<List<MediaScrubberEntry>> _readScrubberIndex(
  MediaLibraryRepository repo,
  _LibraryQueryParts parts,
) async {
  try {
    final db = repo._db;
    final m = db.media;
    final d = parts.dives;
    final dateKey = repo._dateKey;
    final nameKey = coalesce<String>([m.originalFilename, m.filePath]);
    final query = db.selectOnly(m).join(parts.joins)
      ..addColumns([
        m.id,
        dateKey,
        nameKey,
        m.contentSizeBytes,
        m.isFavorite,
        m.diveId,
        d.diveNumber,
        d.diveDateTime,
        parts.sites.name,
        m.siteId,
        parts.attachedSites.name,
        m.equipmentId,
        parts.equipment.name,
        m.diveCenterId,
        parts.diveCenters.name,
      ])
      ..where(parts.where)
      ..orderBy(parts.orderBy);
    final rows = await query.get();
    DateTime? utc(int? millis) => millis == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
    return [
      for (final row in rows)
        MediaScrubberEntry(
          id: row.read(m.id)!,
          takenAt: utc(row.read(dateKey))!,
          fileName: row.read(nameKey),
          fileSize: row.read(m.contentSizeBytes),
          isFavorite: row.read(m.isFavorite) ?? false,
          diveId: row.read(m.diveId),
          diveNumber: row.read(d.diveNumber),
          // Wall-clock-as-UTC, as getPage reads it.
          diveDateTime: utc(row.read(d.diveDateTime)),
          siteName: row.read(parts.sites.name),
          siteId: row.read(m.siteId),
          attachedSiteName: row.read(parts.attachedSites.name),
          equipmentId: row.read(m.equipmentId),
          attachedEquipmentName: row.read(parts.equipment.name),
          diveCenterId: row.read(m.diveCenterId),
          attachedDiveCenterName: row.read(parts.diveCenters.name),
        ),
    ];
  } catch (e, stackTrace) {
    MediaLibraryRepository._log.error(
      'Failed to read the media library scrubber index',
      error: e,
      stackTrace: stackTrace,
    );
    rethrow;
  }
}
