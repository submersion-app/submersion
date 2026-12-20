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
          SUM(NULLIF(d.rating, 0)) AS rating_sum, COUNT(NULLIF(d.rating, 0)) AS rating_n,
          MIN(d.dive_date_time) AS first_dive, MAX(d.dive_date_time) AS last_dive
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
              firstDive: _utc(r.read<int>('first_dive')),
              lastDive: _utc(r.read<int>('last_dive')),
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

  /// For each on-map site, how many dives under [filter] carry each value
  /// of [category]: siteId to key to dives. A dive with no value counts under
  /// [kSiteMapNoValueKey], so a site's counts add up to its dive count
  /// (except dive type, where a dive with several types counts once under
  /// each).
  ///
  /// Every category reads the same scope as [getSiteMapAggregates]. For gas,
  /// a dive excluded from gas statistics and a gauge dive count as no value.
  Future<Map<String, Map<String, int>>> getSiteMapCategoryCounts({
    required SiteMapCategory category,
    required VisibilityScales scales,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
    String? customFieldKey,
  }) async {
    try {
      final q = _siteMapCategoryQuery(
        category,
        scales,
        diverId,
        filter,
        customFieldKey,
      );
      final rows = await _db
          .customSelect(
            'SELECT site_id, k, COUNT(*) AS n FROM (${q.sql}) '
            'GROUP BY site_id, k',
            variables: [for (final p in q.params) Variable(p)],
          )
          .get();
      final result = <String, Map<String, int>>{};
      for (final r in rows) {
        final site = result[r.read<String>('site_id')] ??= {};
        site[r.read<String>('k')] = r.read<int>('n');
      }
      return result;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get site map category counts',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// One row per (dive, key): `site_id` and `k`. Bind order follows the SQL
  /// text, so parameters in the SELECT list come before the WHERE clause's.
  ({String sql, List<Object?> params}) _siteMapCategoryQuery(
    SiteMapCategory category,
    VisibilityScales scales,
    String? diverId,
    DiveFilterState filter,
    String? customFieldKey,
  ) {
    final df = _diveFilter(filter, alias: 'd');
    final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
    final where = [?diverId, ...df.params];
    String select(String key, {String joins = ''}) =>
        "SELECT s.id AS site_id, COALESCE($key, '') AS k "
        'FROM dives d JOIN dive_sites s ON s.id = d.site_id $joins '
        'WHERE ${_siteOnMapSql('s')} $diverFilter ${df.clause}';

    switch (category) {
      case SiteMapCategory.tide:
        // One state per dive, the latest record's, so a dive whose tide was
        // looked up twice still counts once.
        return (
          sql: select(
            '(SELECT t.tide_state FROM tide_records t '
            'WHERE t.dive_id = d.id ORDER BY t.created_at DESC, t.id LIMIT 1)',
          ),
          params: where,
        );
      case SiteMapCategory.course:
        return (
          sql: select(
            'c.name',
            joins: 'LEFT JOIN courses c ON c.id = d.course_id',
          ),
          params: where,
        );
      case SiteMapCategory.customField:
        // The picked key's value, trimmed, one per dive; none picked leaves
        // every dive without a value.
        if (customFieldKey == null) {
          return (sql: select('NULL'), params: where);
        }
        return (
          sql: select(
            "(SELECT NULLIF(TRIM(f.field_value), '') "
            'FROM dive_custom_fields f WHERE f.dive_id = d.id '
            "AND f.field_key = ? AND TRIM(f.field_value) <> '' "
            'ORDER BY f.sort_order, f.id LIMIT 1)',
          ),
          params: [customFieldKey, ...where],
        );
      case SiteMapCategory.tag:
        // Keyed by name, so tags with one name read as one; a dive with
        // several tags counts once under each, as dive type does.
        final tagged =
            'SELECT DISTINCT d.id AS dive_id, s.id AS site_id, tg.name AS k '
            'FROM dive_tags dt JOIN tags tg ON tg.id = dt.tag_id '
            'JOIN dives d ON d.id = dt.dive_id '
            'JOIN dive_sites s ON s.id = d.site_id '
            'WHERE ${_siteOnMapSql('s')} $diverFilter ${df.clause}';
        final untagged =
            "SELECT d.id AS dive_id, s.id AS site_id, '' AS k "
            'FROM dives d JOIN dive_sites s ON s.id = d.site_id '
            'WHERE ${_siteOnMapSql('s')} $diverFilter ${df.clause} '
            // A link whose tag has not synced in yet tags nothing, so the
            // dive still counts here.
            'AND NOT EXISTS (SELECT 1 FROM dive_tags x '
            'JOIN tags xt ON xt.id = x.tag_id WHERE x.dive_id = d.id)';
        return (
          sql: '$tagged UNION ALL $untagged',
          params: [...where, ...where],
        );
      case SiteMapCategory.gas:
        return (
          sql: select(
            "CASE WHEN d.excluded_from_gas_stats = 0 "
            "AND d.dive_mode <> 'gauge' THEN ${diveGasClassSql('d')} END",
          ),
          params: where,
        );
      case SiteMapCategory.circuit:
        return (sql: select("NULLIF(d.dive_mode, '')"), params: where);
      case SiteMapCategory.entry:
        return (
          sql: select(
            "COALESCE(NULLIF(d.entry_method, ''), "
            "${singleSiteEntryMethodSql('s.entry_method')})",
          ),
          params: where,
        );
      case SiteMapCategory.waterType:
        return (sql: select(diveEffectiveWaterTypeSql('d')), params: where);
      case SiteMapCategory.visibility:
        // The visibility card's own branches, so a band here is the band
        // the card shows for the same dive.
        final waterType = VisibilityBandSql.waterTypeExpr('d', 's');
        final band =
            'CASE WHEN d.visibility_meters IS NULL '
            'AND d.visibility_min_meters IS NULL '
            'AND d.visibility_max_meters IS NULL '
            "AND (d.visibility IS NULL OR d.visibility = '') THEN NULL "
            '${VisibilityBandSql.whenBranches('d.', waterType: waterType)} '
            "ELSE 'legacy_' || d.visibility END";
        return (
          sql: select(band, joins: VisibilityBandSql.tripJoins('d')),
          params: [...VisibilityBandSql.params(scales), ...where],
        );
      case SiteMapCategory.diveType:
        final typed =
            'SELECT s.id AS site_id, ddt.dive_type_id AS k '
            'FROM dive_dive_types ddt JOIN dives d ON d.id = ddt.dive_id '
            'JOIN dive_sites s ON s.id = d.site_id '
            'WHERE ${_siteOnMapSql('s')} $diverFilter ${df.clause}';
        final untyped =
            "${select("''")} AND NOT EXISTS "
            '(SELECT 1 FROM dive_dive_types x WHERE x.dive_id = d.id)';
        return (sql: '$typed UNION ALL $untyped', params: [...where, ...where]);
    }
  }

  /// Pairs of sites dived one after the other under [filter], oldest first.
  ///
  /// Dives are taken in date order among those on the map, so a dive with no
  /// site, or at a site the map cannot draw, is skipped and its neighbours
  /// are joined. Repeat dives at one site make no hop, and a pair travelled
  /// both ways is one pair with [SiteJourneyPair.siteAId] the smaller id.
  Future<List<SiteJourneyPair>> getSiteJourneyPairs({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final df = _diveFilter(filter, alias: 'd');
      final diverFilter = diverId != null ? 'AND d.diver_id = ?' : '';
      final rows = await _db
          .customSelect(
            '''
        WITH placed AS (
          SELECT d.site_id AS site_id, d.dive_date_time AS t,
            LAG(d.site_id) OVER (ORDER BY d.dive_date_time, d.id) AS prev
          FROM dives d JOIN dive_sites s ON s.id = d.site_id
          WHERE ${_siteOnMapSql('s')} $diverFilter ${df.clause}
        ), hops AS (
          SELECT MIN(site_id, prev) AS a, MAX(site_id, prev) AS b, t
          FROM placed WHERE prev IS NOT NULL AND prev <> site_id
        )
        SELECT hops.a AS a, hops.b AS b, COUNT(*) AS trips, MAX(hops.t) AS t,
          sa.latitude AS lat_a, sa.longitude AS lon_a,
          sb.latitude AS lat_b, sb.longitude AS lon_b
        FROM hops
        JOIN dive_sites sa ON sa.id = hops.a
        JOIN dive_sites sb ON sb.id = hops.b
        GROUP BY hops.a, hops.b
        ORDER BY t, hops.a, hops.b
        ''',
            variables: [
              for (final p in [?diverId, ...df.params]) Variable(p),
            ],
          )
          .get();
      return [
        for (final r in rows)
          SiteJourneyPair(
            siteAId: r.read<String>('a'),
            siteBId: r.read<String>('b'),
            latitudeA: r.read<double>('lat_a'),
            longitudeA: r.read<double>('lon_a'),
            latitudeB: r.read<double>('lat_b'),
            longitudeB: r.read<double>('lon_b'),
            trips: r.read<int>('trips'),
            lastTravelled: DateTime.fromMillisecondsSinceEpoch(
              r.read<int>('t'),
              isUtc: true,
            ),
          ),
      ];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get site journey pairs',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// A dive time read back from the table, as the journey query reads it.
  DateTime _utc(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

  /// A SUM over an integer column (rating) is an int and over a real one a
  /// double, so the raw value is read as a num.
  SumCount _sumCount(QueryRow r, String sum, String count) =>
      SumCount(((r.data[sum] as num?) ?? 0).toDouble(), r.read<int>(count));
}
