import 'package:drift/drift.dart';

import 'package:submersion/core/data/visibility/shared_item_policy.dart';
import 'package:submersion/core/data/visibility/visibility_filter.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/trips/data/side_trip_sql.dart';
import 'package:submersion/features/trips/domain/entities/trip_map_point.dart';

/// A position a map can place: both coordinates set and inside their ranges,
/// as `isUsableMapPoint` holds for points already read. A bad import can
/// store a swapped or wrapped position; it is left off the maps.
String _onMap(String lat, String lon) =>
    '$lat BETWEEN -90 AND 90 AND $lon BETWEEN -180 AND 180';

/// The read behind every trip map (issue #5886): the Trips list's world map,
/// its card maps and a planned trip's banner.
class TripMapPointQueries {
  AppDatabase get _db => DatabaseService.instance.database;
  final _log = LoggerService.forClass(TripMapPointQueries);

  /// Every trip's places, keyed by trip id; a trip with none has no entry.
  ///
  /// One query for every trip, so a list of hundreds of trips costs one
  /// read. A place is the site of a dive the trip's Dives tab lists
  /// ([diverId]'s own, planned ones included, drafts left out), a wished
  /// site, or an itinerary day with a position on a trip that has dates.
  /// A larger trip counts its side trips' places, as its dive figures do.
  /// Only trips [diverId] can see are read. A side trip hidden from them
  /// adds none of its wishes or stops to its larger trip; their own dives
  /// on it still count, as the larger trip's Dives tab lists them.
  Future<Map<String, List<TripMapPoint>>> getTripMapPoints({
    String? diverId,
  }) async {
    try {
      SqlFragment visible(String alias) => VisibilityFilter.sqlFragment(
        tableAlias: alias,
        diverId: diverId,
        conjunction: 'AND',
        kind: SharedItemKind.trip,
      );
      final diveTrip = visible('t');
      final wishTrip = visible('t'), wishHome = visible('h');
      final stopTrip = visible('t'), stopHome = visible('h');
      final diveJoin = tripDivesJoinSql(
        tripAlias: 't',
        diveAlias: 'd',
        joinKind: 'INNER',
        extraOn:
            ' AND d.is_draft = 0'
            '${diverId != null ? ' AND d.diver_id = ?' : ''}',
      );
      final homesJoin = tripHomesJoinSql(tripAlias: 't', homeAlias: 'h');
      final rows = await _db
          .customSelect(
            '''
        -- stats-scope-exempt: a map shows the dives the trip's Dives tab
        -- lists, excluded ones included
        SELECT t.id AS trip_id, 'diveSite' AS kind, s.id AS site_id,
          s.name AS label, s.latitude AS lat, s.longitude AS lon,
          NULL AS day_date
        FROM trips t
        $diveJoin
        JOIN dive_sites s ON s.id = d.site_id
        WHERE ${_onMap('s.latitude', 's.longitude')}
        ${diveTrip.whereClause}
        UNION ALL
        SELECT t.id, 'wishedSite', s.id, s.name, s.latitude, s.longitude,
          NULL
        FROM trips t
        $homesJoin
        JOIN trip_site_wishes w ON w.trip_id = h.id
        JOIN dive_sites s ON s.id = w.site_id
        WHERE ${_onMap('s.latitude', 's.longitude')}
        ${wishTrip.whereClause}${wishHome.whereClause}
        UNION ALL
        SELECT t.id, 'itineraryStop', NULL, i.port_name, i.latitude,
          i.longitude, i.date
        FROM trips t
        $homesJoin
        JOIN trip_itinerary_days i ON i.trip_id = h.id
        WHERE ${_onMap('i.latitude', 'i.longitude')}
          AND h.start_date IS NOT NULL
        ${stopTrip.whereClause}${stopHome.whereClause}
      ''',
            variables: [
              if (diverId != null) Variable.withString(diverId),
              ...diveTrip.variables,
              ...wishTrip.variables,
              ...wishHome.variables,
              ...stopTrip.variables,
              ...stopHome.variables,
            ],
          )
          .get();

      final byTrip = <String, List<TripMapPoint>>{};
      for (final row in rows) {
        final tripId = row.read<String>('trip_id');
        final dayMs = row.read<int?>('day_date');
        byTrip
            .putIfAbsent(tripId, () => [])
            .add(
              TripMapPoint(
                tripId: tripId,
                latitude: row.read<double>('lat'),
                longitude: row.read<double>('lon'),
                kind: TripMapPointKind.values.byName(row.read<String>('kind')),
                label: row.read<String?>('label') ?? '',
                siteId: row.read<String?>('site_id'),
                date: dayMs == null
                    ? null
                    : DateTime.fromMillisecondsSinceEpoch(dayMs),
              ),
            );
      }
      return byTrip;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get trip map points',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}
