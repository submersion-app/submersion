import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart'
    show GeoPoint;
import 'package:submersion/features/dive_sites/domain/models/site_area_anchor.dart';
import 'package:submersion/features/dive_sites/domain/utils/area_place_name.dart';
import 'package:submersion/features/trips/data/repositories/trip_reads.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart' as domain;
import 'package:submersion/features/trips/domain/services/trip_dive_days.dart';

/// Finds the area of a dive that has no GPS, from the trip it belongs to.
///
/// A trip's dives cluster: once one dive of a trip has a named site, the
/// rest were very likely there or nearby. So the site picker leads with the
/// trip's sites, and a diver naming a trip's sites types the first one and
/// taps the rest.
///
/// A dive in no trip has no inferred area (#5191): a diver who dives a
/// different lake every day gets nothing from yesterday's lake, and the
/// picker asks the device where it is instead.
class SiteAreaAnchorRepository {
  SiteAreaAnchorRepository({AppDatabase? database}) : _database = database;

  final AppDatabase? _database;

  /// Trips, dives and sites are all read from this one database.
  AppDatabase get _db => _database ?? DatabaseService.instance.database;

  /// The area of a dive at [at]: the sites of its trip. Null when no trip
  /// holds or covers the dive, or its trip has no dive at a site yet.
  ///
  /// The trip is [tripId], else the trip whose dates cover the calendar day
  /// of [at] (the trip a downloaded dive is filed into; when trips overlap,
  /// the one that started last). A side trip counts as part of its parent,
  /// as everywhere else trips are counted (#3658): the dives are those of
  /// the parent and its side trips, plus those filed into no trip whose day
  /// falls within the parent's dates. An unfiled dive in two overlapping
  /// trips counts for both.
  ///
  /// [at] is the dive's wall-clock time stamped as UTC, as dive times are
  /// stored. [excludeDiveIds] leaves out the dive being edited. With no
  /// [diverId] dives of every diver are considered.
  Future<SiteAreaAnchor?> forDive({
    required DateTime at,
    String? tripId,
    String? diverId,
    List<String> excludeDiveIds = const [],
  }) async {
    final filed = await _tripOf(at: at, tripId: tripId, diverId: diverId);
    if (filed == null) return null;
    final (:trip, :tripIds) = await _journeyOf(filed);

    final dives = _db.dives;
    final sites = _db.diveSites;
    // A dive's own time: its entry time when it has one, else its date.
    final when = coalesce<int>([dives.entryTime, dives.diveDateTime]);
    final gap = (when - Variable<int>(at.millisecondsSinceEpoch)).abs();
    // The trip's days as dive times are stored, wall clock stamped UTC:
    // from the first day's midnight to the instant before the day after
    // the last.
    // A trip with no dates has no days, so no unfiled dive falls in it
    // (issue #5287).
    final tripStart = trip.startDate, tripEnd = trip.endDate;
    final Expression<bool> unfiledInTrip;
    if (tripStart == null || tripEnd == null) {
      unfiledInTrip = const Constant(false);
    } else {
      final first = tripDay(tripStart);
      final last = tripDay(tripEnd);
      final from = DateTime.utc(first.year, first.month, first.day);
      final until = DateTime.utc(last.year, last.month, last.day + 1);
      unfiledInTrip =
          dives.tripId.isNull() &
          when.isBiggerOrEqualValue(from.millisecondsSinceEpoch) &
          when.isSmallerThanValue(until.millisecondsSinceEpoch);
    }

    final query =
        _db.selectOnly(dives).join([
            innerJoin(sites, sites.id.equalsExp(dives.siteId)),
          ])
          ..addColumns([
            sites.id,
            sites.latitude,
            sites.longitude,
            sites.island,
            sites.region,
            sites.country,
          ])
          // A plan says where the diver means to go, not where they were.
          ..where(dives.isPlanned.equals(false))
          ..where(dives.tripId.isIn(tripIds) | unfiledInTrip);
    if (diverId != null) query.where(dives.diverId.equals(diverId));
    if (excludeDiveIds.isNotEmpty) {
      query.where(dives.id.isNotIn(excludeDiveIds));
    }
    // Nearest in time first; the id keeps the answer stable when two dives
    // are equally near.
    query.orderBy([
      OrderingTerm(expression: gap),
      OrderingTerm(expression: dives.id),
    ]);

    final rows = await query.get();
    if (rows.isEmpty) return null;
    final located = rows
        .where(
          (row) =>
              row.read(sites.latitude) != null &&
              row.read(sites.longitude) != null,
        )
        .firstOrNull;
    return SiteAreaAnchor(
      point: located == null
          ? null
          : GeoPoint(
              located.read(sites.latitude)!,
              located.read(sites.longitude)!,
            ),
      placeLabel: located == null
          ? null
          : areaPlaceName(
              island: located.read(sites.island),
              region: located.read(sites.region),
              country: located.read(sites.country),
            ),
      siteIds: {for (final row in rows) row.read(sites.id)!},
    );
  }

  /// The trip the dive at [at] belongs to: [tripId] while it still exists,
  /// else the one covering its day.
  Future<domain.Trip?> _tripOf({
    required DateTime at,
    String? tripId,
    String? diverId,
  }) async {
    if (tripId != null) {
      final filed = await readTripById(_db, tripId);
      if (filed != null) return filed;
    }
    return readTripForDate(_db, at, diverId: diverId);
  }

  /// The whole journey [filed] is part of: its parent when it is a valid
  /// side trip, else itself, with the ids of that trip and its valid side
  /// trips. The side-trip rule is that of `side_trip_sql.dart`: a parent
  /// that is missing, has a parent of its own, or is the trip itself reads
  /// as no parent.
  Future<({domain.Trip trip, List<String> tripIds})> _journeyOf(
    domain.Trip filed,
  ) async {
    var root = filed;
    final parentId = filed.parentTripId;
    if (parentId != null && parentId != filed.id) {
      final parent = await readTripById(_db, parentId);
      if (parent != null && parent.parentTripId == null) root = parent;
    }
    if (root.parentTripId != null) {
      return (trip: root, tripIds: [root.id]);
    }
    final trips = _db.trips;
    final sideTrips =
        await (_db.selectOnly(trips)
              ..addColumns([trips.id])
              ..where(
                trips.parentTripId.equals(root.id) &
                    trips.id.equals(root.id).not(),
              ))
            .map((row) => row.read(trips.id)!)
            .get();
    return (trip: root, tripIds: [root.id, ...sideTrips]);
  }

  /// The area of a selection of dives edited together: that of the
  /// earliest of them, with every selected dive left out. Null for an
  /// empty selection or one whose dives are gone.
  Future<SiteAreaAnchor?> forDives(
    List<String> diveIds, {
    String? diverId,
  }) async {
    if (diveIds.isEmpty) return null;
    final dives = _db.dives;
    final when = coalesce<int>([dives.entryTime, dives.diveDateTime]);
    final earliest =
        await (_db.selectOnly(dives)
              ..addColumns([when, dives.tripId])
              ..where(dives.id.isIn(diveIds))
              ..orderBy([
                OrderingTerm(expression: when),
                OrderingTerm(expression: dives.id),
              ])
              ..limit(1))
            .getSingleOrNull();
    if (earliest == null) return null;
    return forDive(
      at: DateTime.fromMillisecondsSinceEpoch(
        earliest.read(when)!,
        isUtc: true,
      ),
      tripId: earliest.read(dives.tripId),
      diverId: diverId,
      excludeDiveIds: diveIds,
    );
  }
}
