part of 'insights_repository.dart';

/// The Insights map's reads for its track, route and trip layers (issue
/// #6086). These records can exist without a dive, so each is drawn with no
/// filter, and under a filter only when one of its dives is in scope.
extension InsightsRepositoryMapRoutes on InsightsRepository {
  /// Emits when a table these layers read changes that
  /// [watchInsightsChanges] does not follow: GPS tracks, underwater tracks,
  /// itinerary days and liveaboard details. Debounced the same way, so a
  /// sync's burst of writes ticks once. (Media has its own stream.)
  Stream<void> watchMapRecordChanges() => _db
      .tableUpdates(
        TableUpdateQuery.allOf([
          TableUpdateQuery.onTable(_db.gpsTracks),
          TableUpdateQuery.onTable(_db.navTracks),
          TableUpdateQuery.onTable(_db.tripItineraryDays),
          TableUpdateQuery.onTable(_db.liveaboardDetailRecords),
        ]),
      )
      .debounce(DiveRepository.changeTickDebounce);

  /// An `EXISTS` over the dives in scope, for a record that belongs to the
  /// dives matching [match] (a condition on the dive aliased `d`), or null
  /// when [filter] keeps every dive: then every record is drawn, with or
  /// without a dive. Its parameters follow the SQL's own order.
  ({String sql, List<Object?> params})? _hasDiveInScope(
    String match,
    String? diverId,
    DiveFilterState filter,
  ) {
    if (_viewFilterOnly(filter, alias: 'd').clause.isEmpty) return null;
    final df = _diveFilter(filter, alias: 'd');
    return (
      sql:
          'EXISTS (SELECT 1 FROM dives d WHERE $match '
          '${diverId != null ? 'AND d.diver_id = ?' : ''} ${df.clause})',
      params: [?diverId, ...df.params],
    );
  }

  /// The finished GPS tracks to draw under [filter], newest first, capped at
  /// [limit], with how many were in scope.
  ///
  /// A track's dives are the ones `GpsTrackMatcher` would put on it: those
  /// starting inside its trimmed window widened by the matcher's tolerance.
  /// Tracks have no owner, so with no filter every track is returned, as
  /// the Tracks page lists them.
  Future<MapTracks> getMapTracks({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
    int limit = kMapTrackLimit,
  }) async {
    try {
      const start = 'COALESCE(g.trim_start_time, g.start_time)';
      const end = 'COALESCE(g.trim_end_time, g.end_time)';
      const toleranceMs = GpsTrackMatcher.toleranceSeconds * 1000;
      final inScope = _hasDiveInScope(
        '${diveStartMillisSql('d')} BETWEEN $start - $toleranceMs '
        'AND $end + $toleranceMs',
        diverId,
        filter,
      );
      final rows = await _db
          .customSelect(
            '''
        SELECT g.id AS id, NULLIF(TRIM(g.name), '') AS name,
          $start AS t0, $end AS t1
        FROM gps_tracks g
        WHERE $end IS NOT NULL ${inScope == null ? '' : 'AND ${inScope.sql}'}
        ORDER BY t0 DESC, g.id
        ''',
            variables: [
              for (final p in inScope?.params ?? const <Object?>[]) Variable(p),
            ],
          )
          .get();
      return MapTracks([
        for (final r in rows.take(limit))
          MapTrackRef(
            id: r.read<String>('id'),
            name: r.read<String?>('name'),
            start: _utc(r.read<int>('t0')),
            end: _utc(r.read<int>('t1')),
          ),
      ], rows.length);
    } catch (e, stackTrace) {
      _log.error('Failed to get map tracks', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// The underwater tracks to draw under [filter]: those the diver owns or
  /// nobody does, with a position on the map, newest first and capped at
  /// [limit]; and how many in scope have no position.
  ///
  /// A track's dive is the one it is linked to. An unlinked track is drawn
  /// only while the filter keeps every dive.
  Future<MapRoutes> getMapRoutes({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
    int limit = kMapRouteLimit,
  }) async {
    try {
      final inScope = _hasDiveInScope('d.id = n.dive_id', diverId, filter);
      final rows = await _db
          .customSelect(
            '''
        SELECT n.id AS id,
          COALESCE(NULLIF(TRIM(n.name), ''), NULLIF(TRIM(n.source_ref), ''))
            AS name,
          n.start_time AS t, n.total_distance AS distance,
          n.max_depth AS depth,
          n.anchor_latitude AS lat, n.anchor_longitude AS lon
        FROM nav_tracks n
        WHERE 1 = 1
          ${diverId != null ? 'AND (n.diver_id = ? OR n.diver_id IS NULL)' : ''}
          ${inScope == null ? '' : 'AND ${inScope.sql}'}
        ORDER BY n.start_time DESC, n.id
        ''',
            variables: [
              for (final p in [?diverId, ...?inScope?.params]) Variable(p),
            ],
          )
          .get();
      final anchored = <MapRouteRef>[];
      var unanchored = 0;
      for (final r in rows) {
        final lat = r.read<double?>('lat'), lon = r.read<double?>('lon');
        if (lat == null ||
            lon == null ||
            lat < -90 ||
            lat > 90 ||
            lon < -180 ||
            lon > 180) {
          unanchored++;
          continue;
        }
        anchored.add(
          MapRouteRef(
            id: r.read<String>('id'),
            name: r.read<String?>('name'),
            start: _utc(r.read<int>('t')),
            distanceMeters: r.read<double?>('distance'),
            maxDepthMeters: r.read<double?>('depth'),
            anchor: LatLng(lat, lon),
          ),
        );
      }
      return MapRoutes(
        anchored.take(limit).toList(),
        anchored.length,
        unanchored,
      );
    } catch (e, stackTrace) {
      _log.error('Failed to get map routes', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// The trips to draw under [filter]: the top-level trips [diverId] can
  /// see, each with its dives in scope (its side trips' included), the
  /// positions of their sites, and its itinerary's route.
  ///
  /// With a filter, a trip none of whose dives is in scope is dropped. With
  /// none, every trip is kept, a trip with only planned dives included. A
  /// kept trip with neither a dive site nor an itinerary stop to place it
  /// by counts as unplaced.
  Future<MapTrips> getMapTrips({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final filtered = _viewFilterOnly(filter, alias: 'd').clause.isNotEmpty;
      final df = _diveFilter(filter, alias: 'd');
      final diveJoin = tripDivesJoinSql(
        tripAlias: 't',
        diveAlias: 'd',
        joinKind: 'INNER',
        extraOn: '${diverId != null ? ' AND d.diver_id = ?' : ''}${df.clause}',
      );
      final diveVariables = [
        for (final p in [?diverId, ...df.params]) Variable<Object>(p!),
      ];
      SqlFragment top() =>
          topLevelTripFilter(diverId: diverId, conjunction: 'AND');
      SqlFragment visible(String alias) => VisibilityFilter.sqlFragment(
        tableAlias: alias,
        diverId: diverId,
        conjunction: 'AND',
        kind: SharedItemKind.trip,
      );

      final tripsTop = top();
      final tripRows = await _db.customSelect('''
        SELECT t.id AS id, t.name AS name, t.start_date AS start_date,
          t.end_date AS end_date, t.trip_type AS trip_type,
          COALESCE(
            (SELECT NULLIF(TRIM(l.vessel_name), '')
             FROM liveaboard_detail_records l WHERE l.trip_id = t.id LIMIT 1),
            NULLIF(TRIM(t.liveaboard_name), '')
          ) AS vessel
        FROM trips t
        WHERE 1 = 1 ${tripsTop.whereClause}
        ORDER BY t.start_date DESC, t.id
        ''', variables: tripsTop.variables).get();

      final countTop = top();
      final countRows = await _db
          .customSelect(
            '''
        SELECT t.id AS trip_id, COUNT(d.id) AS n
        FROM trips t
        $diveJoin
        WHERE 1 = 1 ${countTop.whereClause}
        GROUP BY t.id
        ''',
            variables: [...diveVariables, ...countTop.variables],
          )
          .get();
      final diveCounts = {
        for (final r in countRows) r.read<String>('trip_id'): r.read<int>('n'),
      };

      final siteTop = top();
      final siteRows = await _db
          .customSelect(
            '''
        SELECT DISTINCT t.id AS trip_id, s.id AS site_id,
          s.latitude AS lat, s.longitude AS lon
        FROM trips t
        $diveJoin
        JOIN dive_sites s ON s.id = d.site_id
        WHERE ${_siteOnMapSql('s')} ${siteTop.whereClause}
        ORDER BY t.id, s.id
        ''',
            variables: [...diveVariables, ...siteTop.variables],
          )
          .get();
      final sitePoints = <String, List<LatLng>>{};
      for (final r in siteRows) {
        (sitePoints[r.read<String>('trip_id')] ??= []).add(
          LatLng(r.read<double>('lat'), r.read<double>('lon')),
        );
      }

      // Itinerary days in order, a larger trip's own and its side trips'
      // (those the diver can see), only for a trip with dates, as the trip
      // maps read them.
      final stopTop = top(), stopHome = visible('h');
      final stopRows = await _db
          .customSelect(
            '''
        SELECT t.id AS trip_id, i.latitude AS lat, i.longitude AS lon
        FROM trips t
        ${tripHomesJoinSql(tripAlias: 't', homeAlias: 'h')}
        JOIN trip_itinerary_days i ON i.trip_id = h.id
        WHERE i.latitude BETWEEN -90 AND 90
          AND i.longitude BETWEEN -180 AND 180
          AND h.start_date IS NOT NULL
          ${stopTop.whereClause}${stopHome.whereClause}
        ORDER BY t.id, i.date, i.day_number, i.id
        ''',
            variables: [...stopTop.variables, ...stopHome.variables],
          )
          .get();
      final dayStops = <String, List<LatLng>>{};
      for (final r in stopRows) {
        (dayStops[r.read<String>('trip_id')] ??= []).add(
          LatLng(r.read<double>('lat'), r.read<double>('lon')),
        );
      }

      final portTop = top();
      final portRows = await _db.customSelect('''
        SELECT t.id AS trip_id,
          l.embark_latitude AS e_lat, l.embark_longitude AS e_lon,
          l.disembark_latitude AS d_lat, l.disembark_longitude AS d_lon
        FROM trips t
        JOIN liveaboard_detail_records l ON l.trip_id = t.id
        WHERE 1 = 1 ${portTop.whereClause}
        ORDER BY t.id, l.id
        ''', variables: portTop.variables).get();
      LatLng? port(QueryRow r, String lat, String lon) {
        final a = r.read<double?>(lat), b = r.read<double?>(lon);
        if (a == null || b == null) return null;
        if (a < -90 || a > 90 || b < -180 || b > 180) return null;
        return LatLng(a, b);
      }

      final ports = <String, ({LatLng? embark, LatLng? disembark})>{};
      for (final r in portRows) {
        ports.putIfAbsent(
          r.read<String>('trip_id'),
          () => (
            embark: port(r, 'e_lat', 'e_lon'),
            disembark: port(r, 'd_lat', 'd_lon'),
          ),
        );
      }

      final placed = <MapTrip>[];
      var unplaced = 0;
      for (final r in tripRows) {
        final id = r.read<String>('id');
        final dives = diveCounts[id] ?? 0;
        if (filtered && dives == 0) continue;
        final startMs = r.read<int?>('start_date');
        final endMs = r.read<int?>('end_date');
        final trip = MapTrip(
          id: id,
          name: r.read<String>('name'),
          // The device's own midnights, as the trip page reads them.
          start: storedTripDay(startMs, endMs),
          end: storedTripDay(endMs, startMs),
          type: TripType.fromName(r.read<String>('trip_type')),
          vesselName: r.read<String?>('vessel'),
          divesInScope: dives,
          sitePoints: sitePoints[id] ?? const [],
          routeStops: [
            ?ports[id]?.embark,
            ...?dayStops[id],
            ?ports[id]?.disembark,
          ],
        );
        if (trip.labelPoint == null) {
          unplaced++;
        } else {
          placed.add(trip);
        }
      }
      return MapTrips(placed, unplaced);
    } catch (e, stackTrace) {
      _log.error('Failed to get map trips', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// The dives behind one trip's label: exactly the dives [getMapTrips]
  /// counted for it, its side trips' included, newest first.
  Future<List<String>> getMapTripDiveIds({
    required String tripId,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) {
    final df = _diveFilter(filter, alias: 'd');
    return _diveIds(
      'SELECT d.id AS id FROM dives d '
      'WHERE ${tripDivesScopeSql('d', '?')} '
      '${_diverClause(diverId)} ${df.clause} '
      'ORDER BY d.dive_date_time DESC, d.id',
      [tripId, tripId, ?diverId, ...df.params],
    );
  }
}
