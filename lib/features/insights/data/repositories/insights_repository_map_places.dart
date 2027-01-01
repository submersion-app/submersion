part of 'insights_repository.dart';

/// A position read from a row that is not a dive site: both coordinates
/// present, finite and in range, or null. A dive centre or a landmark with
/// half a position, or one off the globe, is counted and never drawn.
LatLng? _placeOnMap(double? latitude, double? longitude) {
  if (latitude == null || longitude == null) return null;
  if (!latitude.isFinite || !longitude.isFinite) return null;
  if (latitude < -90 || latitude > 90) return null;
  if (longitude < -180 || longitude > 180) return null;
  return LatLng(latitude, longitude);
}

/// The Insights map's reads for its places layers (issue #6306): dive
/// centres with their gas fills, the sites a chamber is measured from,
/// wished sites, sites not dived and site landmarks.
extension InsightsRepositoryMapPlaces on InsightsRepository {
  /// Emits when a table these layers read changes that
  /// [watchInsightsChanges] does not follow: the trip gas ledger, a
  /// cylinder's own fills, site wishes, site features, and what decides
  /// which sites a profile sees (its hides, its shares and the shared
  /// libraries it belongs to). Debounced the same way.
  Stream<void> watchMapPlaceChanges() => _db
      .tableUpdates(
        TableUpdateQuery.allOf([
          TableUpdateQuery.onTable(_db.tripCylinderEvents),
          TableUpdateQuery.onTable(_db.tripCylinders),
          TableUpdateQuery.onTable(_db.cylinderFills),
          TableUpdateQuery.onTable(_db.tripSiteWishes),
          TableUpdateQuery.onTable(_db.siteFeatures),
          TableUpdateQuery.onTable(_db.siteHides),
          TableUpdateQuery.onTable(_db.siteShares),
          TableUpdateQuery.onTable(_db.sharedLibraryMemberships),
        ]),
      )
      .debounce(DiveRepository.changeTickDebounce);

  /// The dive centres of [diverId] (the Dive centres list's own scope) with
  /// what happened there under [filter]: the dives that name the centre,
  /// and the gas fills on the trip ledger that do.
  ///
  /// A fill follows the filter through its trip: with a view filter on it
  /// counts only when its trip, one of that trip's side trips or its parent
  /// has a dive in scope. With no view filter every centre with a position
  /// is drawn, one with nothing there included; with one, only centres with
  /// a dive or a fill counted.
  Future<MapDiveCentres> getMapDiveCentres({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final filtered = _viewFilterOnly(filter, alias: 'd').clause.isNotEmpty;
      final df = _diveFilter(filter, alias: 'd');
      final diver = diverId != null ? 'AND d.diver_id = ? ' : '';
      final diveVariables = [
        for (final p in [?diverId, ...df.params]) Variable<Object>(p!),
      ];

      final centreRows = await _db
          .customSelect(
            'SELECT c.id AS id, c.name AS name, c.latitude AS lat, '
            'c.longitude AS lon FROM dive_centers c '
            'WHERE 1 = 1 ${diverId != null ? 'AND c.diver_id = ? ' : ''}'
            'ORDER BY c.name, c.id',
            variables: [?(diverId == null ? null : Variable(diverId))],
          )
          .get();

      final diveRows = await _db
          .customSelect(
            'SELECT d.dive_center_id AS centre, COUNT(*) AS n, '
            'MIN(d.dive_date_time) AS first, MAX(d.dive_date_time) AS last '
            'FROM dives d WHERE d.dive_center_id IS NOT NULL '
            '$diver${df.clause} GROUP BY d.dive_center_id',
            variables: diveVariables,
          )
          .get();
      final dives = {
        for (final r in diveRows)
          r.read<String>('centre'): (
            r.read<int>('n'),
            _utc(r.read<int>('first')),
            _utc(r.read<int>('last')),
          ),
      };

      final visible = VisibilityFilter.sqlFragment(
        tableAlias: 't',
        diverId: diverId,
        conjunction: 'AND',
        kind: SharedItemKind.trip,
      );
      // The trips whose fills count: one with a dive in scope, the parent
      // of one and the side trips of one, as the trip pages count a ledger.
      // Worked out once, ahead of the fills, so a fill is tested against a
      // ready set and never by a search of the dives of its own.
      final scopeTrips = filtered
          ? 'WITH scope_trips(id) AS (SELECT DISTINCT d.trip_id FROM dives d '
                'WHERE d.trip_id IS NOT NULL $diver${df.clause}), '
                'counted_trips(id) AS (SELECT id FROM scope_trips '
                'UNION SELECT (${validParentIdSql('st.id')}) '
                'FROM scope_trips st '
                'UNION SELECT x.id FROM trips x '
                'WHERE (${validParentIdSql('x.id')}) '
                'IN (SELECT id FROM scope_trips)) '
          : '';
      final inScope = filtered
          ? 'AND t.id IN (SELECT id FROM counted_trips)'
          : '';
      final fillRows = await _db
          .customSelect(
            '''
        $scopeTrips
        SELECT e.dive_center_id AS centre, e.o2_percent AS o2,
          e.he_percent AS he, e.analyzed_o2 AS ao2, e.analyzed_he AS ahe,
          COUNT(*) AS n
        FROM trip_cylinder_events e
        JOIN trip_cylinders tc ON tc.id = e.trip_cylinder_id
        JOIN trips t ON t.id = tc.trip_id
        WHERE e.kind = 'fill' ${visible.whereClause} $inScope
        GROUP BY e.dive_center_id, e.o2_percent, e.he_percent,
          e.analyzed_o2, e.analyzed_he
        ''',
            // The trips in scope are named first in the text.
            variables: [if (filtered) ...diveVariables, ...visible.variables],
          )
          .get();
      final fills = <String, Map<MapFillMix, int>>{};
      var fillsNoCentre = 0;
      for (final r in fillRows) {
        final centre = r.read<String?>('centre');
        final n = r.read<int>('n');
        if (centre == null) {
          fillsNoCentre += n;
          continue;
        }
        final mix = fillMixOf(
          o2: r.read<double?>('o2'),
          he: r.read<double?>('he'),
          analyzedO2: r.read<double?>('ao2'),
          analyzedHe: r.read<double?>('ahe'),
        );
        final byMix = fills[centre] ??= {};
        byMix[mix] = (byMix[mix] ?? 0) + n;
      }

      final passport = await _db
          .customSelect(
            'SELECT EXISTS (SELECT 1 FROM cylinder_fills f WHERE 1 = 1 '
            '${diverId != null ? 'AND (f.diver_id = ? OR f.diver_id IS NULL)' : ''}'
            ') AS has',
            variables: [?(diverId == null ? null : Variable(diverId))],
          )
          .getSingle();

      final centres = <MapDiveCentre>[];
      var noPosition = 0;
      for (final r in centreRows) {
        final id = r.read<String>('id');
        final counted = dives[id];
        final byMix = fills[id] ?? const <MapFillMix, int>{};
        final fillCount = byMix.values.fold<int>(0, (n, v) => n + v);
        // A fill that names another profile's centre is in neither figure.
        if (filtered && counted == null && fillCount == 0) continue;
        final position = _placeOnMap(
          r.read<double?>('lat'),
          r.read<double?>('lon'),
        );
        if (position == null) {
          noPosition++;
          continue;
        }
        centres.add(
          MapDiveCentre(
            id: id,
            name: r.read<String>('name'),
            position: position,
            dives: counted?.$1 ?? 0,
            firstDive: counted?.$2,
            lastDive: counted?.$3,
            fills: fillCount,
            fillsByMix: Map.unmodifiable(byMix),
          ),
        );
      }
      return MapDiveCentres(
        centres: centres,
        noPosition: noPosition,
        fillsNoCentre: fillsNoCentre,
        hasPassportFills: passport.read<int>('has') == 1,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get map dive centres',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The dives behind one centre's mark: exactly the dives
  /// [getMapDiveCentres] counted there, newest first.
  Future<List<String>> getMapDiveCentreDiveIds({
    required String centreId,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) {
    final df = _diveFilter(filter, alias: 'd');
    return _diveIds(
      'SELECT d.id AS id FROM dives d WHERE d.dive_center_id = ? '
      '${diverId != null ? 'AND d.diver_id = ? ' : ''}${df.clause} '
      'ORDER BY d.dive_date_time DESC, d.id',
      [centreId, ?diverId, ...df.params],
    );
  }

  /// A dive of [diverId] at the site [siteRef] among the dives the trip
  /// [tripRef] counts (its own and its side trips'): one that happened, or
  /// with [undived] a plan nobody has dived. The trip page reads a wish
  /// this way (`tripSiteWishStatus`), and so must the map, or it would
  /// star a site the trip page ticks as dived.
  String _wishDiveSql(
    String tripRef,
    String siteRef,
    String? diverId, {
    required bool undived,
  }) =>
      'SELECT 1 FROM dives wd WHERE ${tripDivesScopeSql('wd', tripRef)} '
      'AND wd.site_id = $siteRef '
      // The plus keeps the diver out of the index choice: asked once per
      // wish, this must be found by its site, not by reading every dive of
      // the diver (both columns are indexed, and SQLite may pick either).
      '${diverId != null ? 'AND +wd.diver_id = ? ' : ''}'
      'AND ${undived ? '' : 'NOT '}${diveUndivedSql('wd')}';

  /// The ids of the sites with a wish that still stands on some trip
  /// [diverId] can see (not ticked off, and not dived on that trip), as a
  /// subquery for `s.id IN (...)`. It names no outer row, so SQLite reads
  /// it once for the whole query: the wish table is indexed by trip, and
  /// asking it site by site would read every wish for every site.
  // stats-scope-exempt: the trip page's dived rule, not the statistics
  // scope (a dive left out of statistics still meets a wish)
  ({String sql, List<Variable<Object>> variables}) _standingWishSites(
    String? diverId,
  ) {
    final trip = VisibilityFilter.sqlFragment(
      tableAlias: 'wt',
      diverId: diverId,
      conjunction: 'AND',
      kind: SharedItemKind.trip,
    );
    return (
      sql:
          'SELECT w.site_id FROM trip_site_wishes w '
          'JOIN trips wt ON wt.id = w.trip_id '
          'WHERE w.checked_off_at IS NULL'
          '${trip.whereClause} AND NOT EXISTS '
          '(${_wishDiveSql('wt.id', 'w.site_id', diverId, undived: false)})',
      variables: [
        ...trip.variables,
        ?(diverId == null ? null : Variable(diverId)),
      ],
    );
  }

  SqlFragment _visibleSite(String alias, String? diverId) =>
      VisibilityFilter.sqlFragment(
        tableAlias: alias,
        diverId: diverId,
        conjunction: 'AND',
        kind: SharedItemKind.site,
      );

  /// The sites the Emergency chambers layer measures from: the visible
  /// sites the map can draw that [diverId] has a stake in, which is a dive
  /// there (logged, planned, or a draft still waiting for its download) or
  /// a wish that still stands. Not the whole library: a diver who keeps a
  /// ten-thousand-site catalogue would pull in nearly every chamber in the
  /// world. The Insights filter does not apply.
  // stats-scope-exempt: a planned dive and a draft are a stake in the
  // site; the wish rule is the trip page's
  Future<List<MapSitePoint>> getMapChamberSites({String? diverId}) async {
    try {
      final visible = _visibleSite('s', diverId);
      final wish = _standingWishSites(diverId);
      // The dived sites are read once, not looked up site by site.
      final rows = await _db
          .customSelect(
            '''
        SELECT s.id AS id, s.name AS name, s.latitude AS lat,
          s.longitude AS lon
        FROM dive_sites s
        WHERE ${_siteOnMapSql('s')}${visible.whereClause}
          AND (s.id IN (SELECT d.site_id FROM dives d WHERE 1 = 1
                ${diverId != null ? 'AND d.diver_id = ?' : ''})
            OR s.id IN (${wish.sql}))
        ORDER BY s.id
        ''',
            variables: [
              ...visible.variables,
              ?(diverId == null ? null : Variable(diverId)),
              ...wish.variables,
            ],
          )
          .get();
      return [
        for (final r in rows)
          MapSitePoint(
            siteId: r.read<String>('id'),
            name: r.read<String>('name'),
            position: LatLng(r.read<double>('lat'), r.read<double>('lon')),
          ),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get map chamber sites',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The sites with a wish that still stands on a trip [diverId] can see,
  /// each with the trips that wish for it (soonest first, undated last),
  /// and how many wished sites the map cannot place. A wish is about a dive
  /// that has not happened, so the Insights filter does not apply.
  // stats-scope-exempt: the trip page's dived rule, not the statistics
  // scope
  Future<MapWishes> getMapWishes({String? diverId}) async {
    try {
      final trip = VisibilityFilter.sqlFragment(
        tableAlias: 'wt',
        diverId: diverId,
        conjunction: 'AND',
        kind: SharedItemKind.trip,
      );
      final site = _visibleSite('s', diverId);
      final diver = [?(diverId == null ? null : Variable<Object>(diverId))];
      final rows = await _db
          .customSelect(
            '''
        SELECT s.id AS site_id, s.name AS site_name, s.latitude AS lat,
          s.longitude AS lon, wt.id AS trip_id, wt.name AS trip_name,
          wt.start_date AS start_date, wt.end_date AS end_date,
          EXISTS (${_wishDiveSql('wt.id', 's.id', diverId, undived: true)})
            AS planned
        FROM trip_site_wishes w
        JOIN trips wt ON wt.id = w.trip_id
        JOIN dive_sites s ON s.id = w.site_id
        WHERE w.checked_off_at IS NULL${trip.whereClause}${site.whereClause}
          AND NOT EXISTS
            (${_wishDiveSql('wt.id', 's.id', diverId, undived: false)})
        ORDER BY wt.start_date IS NULL, wt.start_date, wt.id
        ''',
            variables: [
              ...diver,
              ...trip.variables,
              ...site.variables,
              ...diver,
            ],
          )
          .get();
      final trips = <String, List<MapWishTrip>>{};
      final places = <String, (String, LatLng)>{};
      final unplaced = <String>{};
      for (final r in rows) {
        final siteId = r.read<String>('site_id');
        final position = _placeOnMap(
          r.read<double?>('lat'),
          r.read<double?>('lon'),
        );
        if (position == null) {
          unplaced.add(siteId);
          continue;
        }
        places[siteId] = (r.read<String>('site_name'), position);
        // A trip's days are the device's own midnights, not wall clock as
        // UTC like a dive's time: read them as the trip page does, or a
        // trip east of Greenwich shows a day early.
        final startMs = r.read<int?>('start_date');
        final endMs = r.read<int?>('end_date');
        (trips[siteId] ??= []).add(
          MapWishTrip(
            tripId: r.read<String>('trip_id'),
            name: r.read<String>('trip_name'),
            start: storedTripDay(startMs, endMs),
            end: storedTripDay(endMs, startMs),
            planned: r.read<int>('planned') == 1,
          ),
        );
      }
      return MapWishes([
        for (final MapEntry(:key, :value) in trips.entries)
          MapWishSite(
            siteId: key,
            name: places[key]!.$1,
            position: places[key]!.$2,
            trips: List.unmodifiable(value),
          ),
      ], unplaced.length);
    } catch (e, stackTrace) {
      _log.error('Failed to get map wishes', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// The visible sites [diverId] has not dived, by the Sites page's own
  /// count: no dive there that passes `DiveStatsScope`, so a site whose
  /// only dives are planned, drafts or left out of statistics is not dived,
  /// there and here. "Not dived" means never, so the Insights filter does
  /// not apply. One the map cannot draw is counted, as that page counts it.
  Future<MapUndived> getMapUndivedSites({String? diverId}) async {
    try {
      final visible = _visibleSite('s', diverId);
      final wish = _standingWishSites(diverId);
      // The dived sites are read once, not looked up site by site. A dive
      // with no site is left out: one NULL would empty a NOT IN.
      final rows = await _db
          .customSelect(
            '''
        SELECT s.id AS id, s.name AS name, s.latitude AS lat,
          s.longitude AS lon,
          COALESCE(NULLIF(TRIM(s.region), ''), NULLIF(TRIM(s.country), ''))
            AS place,
          s.id IN (${wish.sql}) AS wished
        FROM dive_sites s
        WHERE 1 = 1${visible.whereClause}
          AND s.id NOT IN (SELECT d.site_id FROM dives d
            WHERE d.site_id IS NOT NULL
            ${DiveStatsScope.and(alias: 'd')}
            ${diverId != null ? 'AND d.diver_id = ?' : ''})
        ORDER BY s.name, s.id
        ''',
            variables: [
              ...wish.variables,
              ...visible.variables,
              ?(diverId == null ? null : Variable(diverId)),
            ],
          )
          .get();
      final sites = [
        for (final r in rows)
          if (_placeOnMap(r.read<double?>('lat'), r.read<double?>('lon'))
              case final position?)
            MapUndivedSite(
              siteId: r.read<String>('id'),
              name: r.read<String>('name'),
              position: position,
              place: r.read<String?>('place'),
              wished: r.read<int>('wished') == 1,
            ),
      ];
      return MapUndived(sites, rows.length - sites.length);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get map undived sites',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The features the diver marked on their sites (wrecks, moorings,
  /// hazards), with each site's name. With a view filter on, those of the
  /// sites with a dive in scope, reached through the dive as the Sites
  /// layer reaches them. With none, those of every site [diverId] can see,
  /// and of any site with a dive of theirs that statistics count: a site
  /// shows its features wherever it has a bubble, so a filter narrows what
  /// is drawn and never adds to it. A feature whose own position the map
  /// cannot draw is counted, not drawn.
  Future<MapLandmarks> getMapLandmarks({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final filtered = _viewFilterOnly(filter, alias: 'd').clause.isNotEmpty;
      final df = _diveFilter(filter, alias: 'd');
      // A dive of the diver's there, counted in statistics and under the
      // filter: what gives the site its bubble on the Sites layer. The
      // dived sites are read once, not looked up feature by feature.
      final dived =
          's.id IN (SELECT d.site_id FROM dives d WHERE 1 = 1 '
          '${diverId != null ? 'AND d.diver_id = ? ' : ''}${df.clause})';
      final diveVariables = [
        for (final p in [?diverId, ...df.params]) Variable<Object>(p!),
      ];
      final visible = VisibilityFilter.sqlFragment(
        tableAlias: 's',
        diverId: diverId,
        conjunction: '',
        kind: SharedItemKind.site,
      );
      final (scope, variables) = filtered
          ? (' AND $dived', diveVariables)
          : visible.isEmpty
          ? ('', const <Variable<Object>>[])
          : (
              ' AND ((${visible.whereClause}) OR $dived)',
              [...visible.variables, ...diveVariables],
            );
      final rows = await _db.customSelect('''
        SELECT f.id AS id, f.site_id AS site_id, s.name AS site_name,
          f.type AS type, f.name AS name, f.latitude AS lat,
          f.longitude AS lon, f.bearing_deg AS bearing,
          f.depth_meters AS depth, f.notes AS notes,
          s.latitude AS site_lat, s.longitude AS site_lon
        FROM site_features f JOIN dive_sites s ON s.id = f.site_id
        WHERE 1 = 1$scope
        ORDER BY f.site_id, f.id
        ''', variables: variables).get();
      final landmarks = [
        for (final r in rows)
          if (_placeOnMap(r.read<double?>('lat'), r.read<double?>('lon'))
              case final position?)
            MapLandmark(
              id: r.read<String>('id'),
              siteId: r.read<String>('site_id'),
              siteName: r.read<String>('site_name'),
              typeName: r.read<String>('type'),
              name: r.read<String>('name'),
              position: position,
              sitePosition: _placeOnMap(
                r.read<double?>('site_lat'),
                r.read<double?>('site_lon'),
              ),
              bearingDeg: r.read<double?>('bearing'),
              depthMeters: r.read<double?>('depth'),
              notes: r.read<String>('notes'),
            ),
      ];
      return MapLandmarks(landmarks, rows.length - landmarks.length);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get map landmarks',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}
