part of 'insights_repository.dart';

/// A GPS fix read from a dive: both coordinates present, in range, and not
/// the 0, 0 a device writes when its receiver had no fix.
LatLng? _plausibleFix(double? latitude, double? longitude) {
  if (latitude == null || longitude == null) return null;
  if (!isPlausibleFix(latitude, longitude)) return null;
  return LatLng(latitude, longitude);
}

/// The Insights map's reads for its dive record layers (issue #6086):
/// entry and exit points, records and planned dives.
extension InsightsRepositoryMapRecords on InsightsRepository {
  /// The GPS fixes of the dives under [filter], newest first, with the
  /// number of dives in scope. A dive with neither a usable entry nor a
  /// usable exit fix is counted and not returned.
  Future<MapDiveFixes> getMapDiveFixes({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final df = _diveFilter(filter, alias: 'd');
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final variables = [
        for (final p in [?diverId, ...df.params]) Variable(p),
      ];
      final rows = await _db.customSelect('''
        SELECT d.id AS id, d.dive_number AS number, d.dive_date_time AS t,
          s.name AS site_name,
          d.entry_latitude AS entry_lat, d.entry_longitude AS entry_lon,
          d.exit_latitude AS exit_lat, d.exit_longitude AS exit_lon
        FROM dives d
        LEFT JOIN dive_sites s ON s.id = d.site_id
        WHERE ((d.entry_latitude IS NOT NULL AND d.entry_longitude IS NOT NULL)
            OR (d.exit_latitude IS NOT NULL AND d.exit_longitude IS NOT NULL))
          $diverFilter ${df.clause}
        ORDER BY d.dive_date_time DESC, d.id
        ''', variables: variables).get();
      final total = await _db
          .customSelect(
            'SELECT COUNT(*) AS n FROM dives d '
            'WHERE 1 = 1 $diverFilter ${df.clause}',
            variables: variables,
          )
          .getSingle();
      final fixes = <MapDiveFix>[];
      for (final r in rows) {
        final entry = _plausibleFix(
          r.read<double?>('entry_lat'),
          r.read<double?>('entry_lon'),
        );
        final exit = _plausibleFix(
          r.read<double?>('exit_lat'),
          r.read<double?>('exit_lon'),
        );
        if (entry == null && exit == null) continue;
        fixes.add(
          MapDiveFix(
            diveId: r.read<String>('id'),
            diveNumber: r.read<int?>('number'),
            date: _utc(r.read<int>('t')),
            siteName: r.read<String?>('site_name'),
            entry: entry,
            exit: exit,
          ),
        );
      }
      return MapDiveFixes(fixes, total.read<int>('n'));
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get map dive fixes',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Where the sites of [diveIds] are, by dive id. A dive with no site, or
  /// with one the map cannot draw, has no entry.
  Future<Map<String, MapDivePlace>> getMapDivePlaces(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return const {};
    try {
      final ids = diveIds.toSet().toList();
      final rows = await _db
          .customSelect(
            'SELECT d.id AS id, s.name AS name, s.latitude AS lat, '
            's.longitude AS lon '
            'FROM dives d JOIN dive_sites s ON s.id = d.site_id '
            'WHERE d.id IN (${List.filled(ids.length, '?').join(', ')}) '
            'AND ${_siteOnMapSql('s')}',
            variables: [for (final id in ids) Variable(id)],
          )
          .get();
      return {
        for (final r in rows)
          r.read<String>('id'): MapDivePlace(
            r.read<String>('name'),
            LatLng(r.read<double>('lat'), r.read<double>('lon')),
          ),
      };
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get map dive places',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The records only a map can show, among the dives under [filter] whose
  /// site the map can draw: the northernmost and southernmost dive (only
  /// when the dives span more than one latitude), and the dive at the
  /// highest altitude (its own, else its site's; above zero only). Ties go
  /// to the earliest dive.
  Future<List<MapRecordEntry>> getMapExtremes({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final df = _diveFilter(filter, alias: 'd');
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final variables = [
        for (final p in [?diverId, ...df.params]) Variable(p),
      ];
      const altitude = 'COALESCE(d.altitude, s.altitude)';
      Future<MapRecordEntry?> one(
        MapRecordKind kind, {
        required String order,
        String where = '',
        bool withValue = false,
      }) async {
        final row = await _db.customSelect('''
          SELECT d.id AS id, d.dive_number AS number, d.dive_date_time AS t,
            s.name AS name, s.latitude AS lat, s.longitude AS lon,
            $altitude AS alt
          FROM dives d JOIN dive_sites s ON s.id = d.site_id
          WHERE ${_siteOnMapSql('s')} $where $diverFilter ${df.clause}
          ORDER BY $order, d.dive_date_time ASC, d.id
          LIMIT 1
          ''', variables: variables).getSingleOrNull();
        if (row == null) return null;
        return MapRecordEntry(
          kind: kind,
          diveId: row.read<String>('id'),
          diveNumber: row.read<int?>('number'),
          date: _utc(row.read<int>('t')),
          siteName: row.read<String>('name'),
          position: LatLng(row.read<double>('lat'), row.read<double>('lon')),
          value: withValue ? row.read<double?>('alt') : null,
        );
      }

      final north = await one(
        MapRecordKind.northernmost,
        order: 's.latitude DESC',
      );
      final south = await one(
        MapRecordKind.southernmost,
        order: 's.latitude ASC',
      );
      // With every dive at one latitude (a new diver at one site) neither
      // is an extreme, and flagging one dive as both would be noise.
      final spread =
          north != null &&
          south != null &&
          north.position!.latitude != south.position!.latitude;
      return [
        if (spread) ...[north, south],
        ?await one(
          MapRecordKind.highestAltitude,
          order: '$altitude DESC',
          where: 'AND $altitude > 0',
          withValue: true,
        ),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get map extremes',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The scope of the Planned dives layer: dives planned and not yet dived
  /// ([diveUndivedSql], so a draft and a mirrored dive that was really
  /// dived are out), for [diverId], under the view filter alone. The
  /// statistics scope is what hides planned dives, so it is not applied.
  ({String where, List<Object?> params}) _plannedScope(
    String? diverId,
    DiveFilterState filter,
  ) {
    final view = _viewFilterOnly(filter, alias: 'd');
    return (
      where:
          '${diveUndivedSql('d')} '
          '${diverId != null ? 'AND d.diver_id = ?' : ''}${view.clause}',
      params: [?diverId, ...view.params],
    );
  }

  /// The sites with a dive planned and not yet dived under [filter], and
  /// the number of such dives the map cannot place.
  ///
  /// A site's `next` is its earliest planned date from the day of [now]
  /// on, in the dives' own convention (the wall clock as UTC); null when
  /// every plan there is before today. [now] defaults to the present.
  Future<MapPlannedSites> getMapPlannedSites({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
    DateTime? now,
  }) async {
    try {
      final scope = _plannedScope(diverId, filter);
      final variables = [for (final p in scope.params) Variable(p)];
      // From the start of today: a dive planned for this morning is still
      // the next one until it is dived.
      final moment = now ?? asWallClockUtc(DateTime.now());
      final from = DateTime.utc(
        moment.year,
        moment.month,
        moment.day,
      ).millisecondsSinceEpoch;
      final rows = await _db
          .customSelect(
            '''
        -- stats-scope-exempt: planned dives are what this layer draws
        SELECT s.id AS site_id, s.name AS name, s.latitude AS lat,
          s.longitude AS lon, COUNT(d.id) AS n,
          MIN(CASE WHEN d.dive_date_time >= ? THEN d.dive_date_time END)
            AS next,
          MIN(d.dive_date_time) AS earliest
        FROM dives d JOIN dive_sites s ON s.id = d.site_id
        WHERE ${scope.where} AND ${_siteOnMapSql('s')}
        GROUP BY s.id
        ORDER BY earliest, s.id
        ''',
            variables: [Variable(from), ...variables],
          )
          .get();
      final unplaced = await _db.customSelect('''
        -- stats-scope-exempt: planned dives are what this layer draws
        SELECT COUNT(*) AS n
        FROM dives d LEFT JOIN dive_sites s ON s.id = d.site_id
        WHERE ${scope.where}
          AND (s.id IS NULL OR NOT (${_siteOnMapSql('s')}))
        ''', variables: variables).getSingle();
      return MapPlannedSites([
        for (final r in rows)
          MapPlannedSite(
            siteId: r.read<String>('site_id'),
            name: r.read<String>('name'),
            position: LatLng(r.read<double>('lat'), r.read<double>('lon')),
            count: r.read<int>('n'),
            next: switch (r.read<int?>('next')) {
              final ms? => _utc(ms),
              null => null,
            },
          ),
      ], unplaced.read<int>('n'));
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get map planned sites',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The dives behind one site's ring on the Planned dives layer: exactly
  /// the dives [getMapPlannedSites] counted there, soonest first.
  Future<List<String>> getMapPlannedDiveIds({
    required String siteId,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) {
    final scope = _plannedScope(diverId, filter);
    return _diveIds(
      '-- stats-scope-exempt: planned dives are what this layer draws\n'
      'SELECT d.id AS id FROM dives d '
      'WHERE ${scope.where} AND d.site_id = ? '
      'ORDER BY d.dive_date_time, d.id',
      [...scope.params, siteId],
    );
  }
}
