part of 'insights_repository.dart';

/// The Insights map's reads about time and about two groups of dives (issue
/// #6431): the time slider's track and the Sites layer's comparison.
extension InsightsRepositoryMapTime on InsightsRepository {
  /// The days with a dive in scope, earliest first, with each one's dives:
  /// a few thousand rows for a 15,000-dive log. Dives the map cannot place
  /// count too, as the slider is about the log and not about the sites.
  ///
  /// `dive_date_time` is the wall clock flagged as UTC, so its UTC date is
  /// the diver's own, as [InsightsRepositoryCalendarDays] reads it.
  Future<List<MapDiveDay>> getMapDiveDayCounts({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final df = _diveFilter(filter, alias: 'd');
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final rows = await _db
          .customSelect(
            '''
        SELECT date(d.dive_date_time / 1000, 'unixepoch') AS day,
          COUNT(*) AS dives
        FROM dives d
        WHERE 1=1 $diverFilter ${df.clause}
        GROUP BY day
        ORDER BY day
        ''',
            variables: [
              for (final p in [?diverId, ...df.params]) Variable(p),
            ],
          )
          .get();
      return [
        for (final r in rows)
          MapDiveDay(
            DateTime.parse('${r.read<String>('day')}T00:00:00Z'),
            r.read<int>('dives'),
          ),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get map dives by day',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Every site the map can draw that a dive of [first] or [second] is at,
  /// with each group's dives there and those in both. The groups are views
  /// of the same logbook: the diver and the statistics scope hold for both.
  Future<List<SiteCompareRow>> getSiteMapCompare({
    String? diverId,
    required DiveFilterState first,
    required DiveFilterState second,
  }) async {
    try {
      final scope = _diveFilter(const DiveFilterState(), alias: 'd');
      // A group with no filter is every dive.
      ({String sql, List<Object?> params}) member(DiveFilterState filter) {
        final ids = buildFilteredDiveIdSubquery(filter);
        return ids.subquery.isEmpty
            ? (sql: '1', params: const [])
            : (sql: 'd.id IN (${ids.subquery})', params: ids.params);
      }

      final a = member(first);
      final b = member(second);
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final rows = await _db
          .customSelect(
            '''
        SELECT s.id AS site_id, s.name AS name,
          s.latitude AS lat, s.longitude AS lon,
          SUM(x.a) AS first, SUM(x.b) AS second, SUM(x.a AND x.b) AS both
        FROM (
          SELECT d.site_id AS site_id, (${a.sql}) AS a, (${b.sql}) AS b
          FROM dives d
          WHERE d.site_id IS NOT NULL $diverFilter ${scope.clause}
        ) x
        JOIN dive_sites s ON s.id = x.site_id
        WHERE (x.a OR x.b) AND ${_siteOnMapSql('s')}
        GROUP BY s.id
        ''',
            variables: [
              for (final p in [
                ...a.params,
                ...b.params,
                ?diverId,
                ...scope.params,
              ])
                Variable(p),
            ],
          )
          .get();
      return [
        for (final r in rows)
          SiteCompareRow(
            siteId: r.read<String>('site_id'),
            name: r.read<String>('name'),
            latitude: r.read<double>('lat'),
            longitude: r.read<double>('lon'),
            counts: SiteCompareCounts(
              r.read<int>('first'),
              r.read<int>('second'),
              r.read<int>('both'),
            ),
          ),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to compare two groups by site',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}
