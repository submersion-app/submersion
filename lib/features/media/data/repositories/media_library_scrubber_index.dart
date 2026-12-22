part of 'media_library_repository.dart';

/// The pieces of one library query that every read of it shares.
class _LibraryQueryParts {
  const _LibraryQueryParts({
    required this.dives,
    required this.sites,
    required this.attachedSites,
    required this.equipment,
    required this.trips,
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

  /// The trip a row is attached to itself (issue #1746).
  final $TripsTable trips;
  final $DiveCentersTable diveCenters;
  final List<Join> joins;
  final List<LibraryGroupKey> groupKeys;
  final Expression<bool> where;
  final List<OrderingTerm> orderBy;
}

/// The joins, where clause, group keys and order every library read of
/// one query shares, so the scrubber index ([getScrubberIndex]) lists rows
/// in exactly [getPage]'s order (issue #5449).
_LibraryQueryParts _libraryQueryParts(
  MediaLibraryRepository repo,
  String? diverId,
  MediaLibraryFilter filter,
  SortState<MediaSortField> sort,
  MediaLibraryGrouping grouping,
) {
  final m = repo._db.media;
  final d = repo._db.dives;
  final s = repo._db.diveSites;
  // The row's own site and equipment links, for the by-dive view's
  // groups of media attached to no dive (issue #4149).
  final attached = repo._db.alias(repo._db.diveSites, 'attached_site');
  final e = repo._db.equipment;
  // The row's own trip (issue #1746), for its By dive group.
  final t = repo._db.trips;
  final c = repo._db.diveCenters;

  final groupKeys = libraryGroupKeys(
    grouping.forSort(sort.field),
    db: repo._db,
    dateDescending: groupsNewestFirst(sort.field, sort.direction),
    dateKey: repo._dateKey,
    dives: d,
    attachedSites: attached,
    equipment: e,
    trips: t,
    diveCenters: c,
  );
  final mode = sort.direction == SortDirection.descending
      ? OrderingMode.desc
      : OrderingMode.asc;
  return _LibraryQueryParts(
    dives: d,
    sites: s,
    attachedSites: attached,
    equipment: e,
    trips: t,
    diveCenters: c,
    // Each to the row's first link of that kind (issue #5272), so a photo
    // on several dives or sites is still one row, under its first.
    joins: [
      leftOuterJoin(d, _first(d, MediaOwnerKind.dive)),
      leftOuterJoin(s, s.id.equalsExp(d.siteId)),
      leftOuterJoin(attached, _first(attached, MediaOwnerKind.site)),
      leftOuterJoin(e, _first(e, MediaOwnerKind.equipment)),
      leftOuterJoin(t, _first(t, MediaOwnerKind.trip)),
      leftOuterJoin(c, _first(c, MediaOwnerKind.diveCenter)),
    ],
    groupKeys: groupKeys,
    where: repo._baseWhere(diverId, filter),
    orderBy: [
      for (final key in groupKeys) key.ordering,
      OrderingTerm(expression: repo._sortExpression(sort.field), mode: mode),
      OrderingTerm(expression: m.id, mode: mode),
    ],
  );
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
        d.id,
        d.diveNumber,
        d.diveDateTime,
        parts.sites.name,
        parts.trips.id,
        parts.trips.name,
        parts.attachedSites.id,
        parts.attachedSites.name,
        parts.equipment.id,
        parts.equipment.name,
        parts.diveCenters.id,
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
          diveId: row.read(d.id),
          diveNumber: row.read(d.diveNumber),
          // Wall-clock-as-UTC, as getPage reads it.
          diveDateTime: utc(row.read(d.diveDateTime)),
          siteName: row.read(parts.sites.name),
          tripId: row.read(parts.trips.id),
          attachedTripName: row.read(parts.trips.name),
          siteId: row.read(parts.attachedSites.id),
          attachedSiteName: row.read(parts.attachedSites.name),
          equipmentId: row.read(parts.equipment.id),
          attachedEquipmentName: row.read(parts.equipment.name),
          diveCenterId: row.read(parts.diveCenters.id),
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

Expression<bool> _first(TableInfo owner, MediaOwnerKind kind) =>
    MediaOwnerLinkRepository.joinsFirstOwner(owner, kind);
