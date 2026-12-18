part of 'insights_repository.dart';

/// Whether the `dive_sites` row aliased [s] can be drawn on a map: both
/// coordinates present and in range. A dive is on the Insights map when its
/// site passes this.
String _siteOnMapSql(String s) =>
    '$s.latitude IS NOT NULL AND $s.longitude IS NOT NULL '
    'AND $s.latitude BETWEEN -90 AND 90 '
    'AND $s.longitude BETWEEN -180 AND 180';

/// The Insights map's reads (issue #5871): one row per site rather than one
/// per dive, so a 15,000-dive log comes back as a few thousand rows.
extension InsightsRepositoryMap on InsightsRepository {
  /// One aggregate per site that has at least one dive on the map under
  /// [filter]. Means are returned as sums and counts so merged bubbles can
  /// weigh sites by their dives.
  Future<List<SiteMapAggregate>> getSiteMapAggregates({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final df = _diveFilter(filter, alias: 'd');
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final rows = await _db
          .customSelect(
            '''
        SELECT
          s.id AS site_id,
          s.name AS name,
          s.latitude AS lat,
          s.longitude AS lon,
          COUNT(d.id) AS dives,
          COALESCE(SUM(${measuredRuntimeSecondsSql('d')}), 0) AS runtime,
          MAX(d.max_depth) AS deepest,
          SUM(d.avg_depth) AS avg_depth_sum, COUNT(d.avg_depth) AS avg_depth_n,
          SUM(d.water_temp) AS temp_sum, COUNT(d.water_temp) AS temp_n,
          SUM(d.rating) AS rating_sum, COUNT(d.rating) AS rating_n
        FROM dives d
        JOIN dive_sites s ON s.id = d.site_id
        WHERE ${_siteOnMapSql('s')} $diverFilter ${df.clause}
        GROUP BY s.id
        ''',
            variables: [
              for (final p in [?diverId, ...df.params]) Variable(p),
            ],
          )
          .get();
      return [
        for (final r in rows)
          SiteMapAggregate(
            siteId: r.read<String>('site_id'),
            name: r.read<String>('name'),
            latitude: r.read<double>('lat'),
            longitude: r.read<double>('lon'),
            values: SiteMapValues(
              diveCount: r.read<int>('dives'),
              runtimeSeconds: r.read<int>('runtime'),
              deepestMeters: r.read<double?>('deepest'),
              averageDepth: _sumCount(r, 'avg_depth_sum', 'avg_depth_n'),
              waterTemperature: _sumCount(r, 'temp_sum', 'temp_n'),
              rating: _sumCount(r, 'rating_sum', 'rating_n'),
            ),
          ),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get site map aggregates',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// A SUM over an integer column (rating) is an int and over a real one a
  /// double, so the raw value is read as a num.
  SumCount _sumCount(QueryRow r, String sum, String count) =>
      SumCount(((r.data[sum] as num?) ?? 0).toDouble(), r.read<int>(count));
}
