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
  /// cylinder's own fills, site wishes, site features, and which sites a
  /// profile hides or shares. Debounced the same way.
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
      // The dives a fill's trip counts toward: its own, its side trips'
      // and its parent's, as the trip pages count a ledger.
      final inScope = filtered
          ? 'AND EXISTS (SELECT 1 FROM dives d WHERE (d.trip_id = t.id '
                'OR d.trip_id IN (${sideTripIdsSql('t.id')}) '
                'OR d.trip_id IN (${validParentIdSql('t.id')})) '
                '$diver${df.clause})'
          : '';
      final fillRows = await _db
          .customSelect(
            '''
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
            variables: [...visible.variables, if (filtered) ...diveVariables],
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
}
