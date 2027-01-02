part of 'insights_repository.dart';

/// Whether the dive [d] has a buddy the rankings count.
// stats-scope-exempt: a condition on one dive of a query that is itself
// scoped; it counts nothing on its own
String _hasCountedBuddySql(String d) =>
    'EXISTS (SELECT 1 FROM dive_buddies cb '
    'WHERE cb.dive_id = $d.id AND ${buddyLinkCountsSql('cb')})';

/// Whether the dive [d] has a counted buddy the map may name.
String _hasNamedBuddySql(String d) =>
    'EXISTS (SELECT 1 FROM dive_buddies nb '
    'JOIN buddies n ON n.id = nb.buddy_id AND n.excluded_from_rankings = 0 '
    'WHERE nb.dive_id = $d.id AND ${buddyLinkCountsSql('nb')})';

/// Whether the dive joined (left) to the site [s] is off the map.
String _siteOffMapSql(String s) =>
    '($s.id IS NULL OR NOT (${_siteOnMapSql(s)}))';

/// The Insights map's reads for the layers drawn around a site: Seasons,
/// Buddies, Current and Wind (issue #6412).
///
/// Each groups in SQL by the site and what the layer counts, so a long log
/// comes back as a few rows per site. A site is here exactly when the Sites
/// layer has a bubble for it: the same scope, diver and map test as
/// [InsightsRepositoryMap.getSiteMapAggregates].
extension InsightsRepositoryMapRings on InsightsRepository {
  /// Each site's dives by month, January first. The month is decoded as
  /// `getDivesBySeason` decodes it, so the map's July is the chart's July.
  Future<Map<String, List<int>>> getMapSiteMonths({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final df = _diveFilter(filter, alias: 'd');
      final rows = await _mapRingRows(
        '''
        SELECT s.id AS site_id,
          CAST(strftime('%m', d.dive_date_time / 1000, 'unixepoch') AS INTEGER) AS month,
          COUNT(*) AS dives
        FROM dives d
        JOIN dive_sites s ON s.id = d.site_id
        WHERE ${_siteOnMapSql('s')} ${_diverClause(diverId)} ${df.clause}
        GROUP BY s.id, month
        ''',
        [?diverId, ...df.params],
      );
      final bySite = <String, List<int>>{};
      for (final r in rows) {
        final months = bySite[r.read<String>('site_id')] ??= List.filled(12, 0);
        months[r.read<int>('month') - 1] = r.read<int>('dives');
      }
      return bySite;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get map site months',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Who each site's dives were with, counted as [getTopBuddies] counts
  /// them. A buddy excluded from the rankings is a placeholder, such as
  /// someone whose name the diver forgot: never named here, but the dive
  /// is a buddy dive all the same.
  Future<MapBuddies> getMapBuddies({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) async {
    try {
      final df = _diveFilter(filter, alias: 'd');
      final params = [?diverId, ...df.params];
      final onMap =
          'WHERE ${_siteOnMapSql('s')} ${_diverClause(diverId)} ${df.clause}';
      final links = await _mapRingRows('''
        SELECT s.id AS site_id, b.id AS buddy_id,
          b.name AS name, b.name_suffix AS suffix,
          COUNT(DISTINCT d.id) AS dives
        FROM dives d
        JOIN dive_sites s ON s.id = d.site_id
        JOIN dive_buddies db ON db.dive_id = d.id
        JOIN buddies b ON b.id = db.buddy_id
        $onMap
          AND b.excluded_from_rankings = 0 AND ${buddyLinkCountsSql('db')}
        GROUP BY s.id, b.id
        ''', params);
      final sites = await _mapRingRows('''
        SELECT site_id, COUNT(*) AS dives,
          SUM(NOT counted) AS no_buddy,
          SUM(counted AND NOT named) AS unnamed
        FROM (
          SELECT s.id AS site_id,
            ${_hasCountedBuddySql('d')} AS counted,
            ${_hasNamedBuddySql('d')} AS named
          FROM dives d
          JOIN dive_sites s ON s.id = d.site_id
          $onMap
        )
        GROUP BY site_id
        ''', params);
      final offMap = await _mapRingRows('''
        SELECT COUNT(*) AS dives
        FROM dives d
        LEFT JOIN dive_sites s ON s.id = d.site_id
        WHERE ${_siteOffMapSql('s')} ${_diverClause(diverId)} ${df.clause}
          AND ${_hasCountedBuddySql('d')}
        ''', params);

      final labels = <String, String>{};
      final byBuddy = <String, Map<String, int>>{};
      for (final r in links) {
        final id = r.read<String>('buddy_id');
        labels[id] = buddyLabel(
          r.read<String>('name'),
          r.read<String?>('suffix'),
        );
        (byBuddy[r.read<String>('site_id')] ??= {})[id] = r.read<int>('dives');
      }
      final bySite = {
        for (final r in sites)
          r.read<String>('site_id'): MapBuddySite(
            byBuddy: byBuddy[r.read<String>('site_id')] ?? const {},
            unnamed: r.read<int>('unnamed'),
            noBuddy: r.read<int>('no_buddy'),
            dives: r.read<int>('dives'),
          ),
      };
      return MapBuddies(
        diverId: diverId,
        buddies: rankBuddies(labels, bySite.values),
        bySite: bySite,
        textOnlyDives: await _mapTextOnlyBuddyDives(diverId, filter),
        offMapDives: offMap.single.read<int>('dives'),
      );
    } catch (e, stackTrace) {
      _log.error('Failed to get map buddies', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// The dives on the map with no counted buddy whose free text names
  /// someone, by the Solo vs Buddy card's rule: a text of "None", or one
  /// that only repeats a person linked to the dive, names nobody.
  Future<int> _mapTextOnlyBuddyDives(
    String? diverId,
    DiveFilterState filter,
  ) async {
    final df = _diveFilter(filter, alias: 'd');
    final rows = await _mapRingRows(
      '''
      SELECT ${soloVsBuddyColumnsSql('d')}
      FROM dives d
      JOIN dive_sites s ON s.id = d.site_id
      WHERE ${_siteOnMapSql('s')} ${_diverClause(diverId)} ${df.clause}
        AND NULLIF(TRIM(d.buddy), '') IS NOT NULL
        AND NOT ${_hasCountedBuddySql('d')}
      ''',
      [?diverId, ...df.params],
    );
    return rows
        .where(
          (r) => LegacyNameParser.namesSomeoneBeside(
            r.read<String?>('buddy_text'),
            r.read<String?>('linked_names')?.split(linkedNamesSeparator) ??
                const <String>[],
          ),
        )
        .length;
  }

  /// The current logged on each site's dives, and on those with no site on
  /// the map.
  Future<MapArrows> getMapCurrents({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) => _mapArrows(
    what: 'currents',
    diverId: diverId,
    filter: filter,
    columns: 'd.current_direction, d.current_strength',
    select:
        'd.current_direction AS direction, d.current_strength AS strength, '
        'COUNT(*) AS dives',
    add: (tally, r) => tally.addCurrent(
      r.read<String?>('direction'),
      r.read<String?>('strength'),
      r.read<int>('dives'),
    ),
  );

  /// The wind recorded on each site's dives, as [getMapCurrents].
  Future<MapArrows> getMapWinds({
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) => _mapArrows(
    what: 'winds',
    diverId: diverId,
    filter: filter,
    columns: 'd.wind_direction',
    select:
        'd.wind_direction AS direction, COUNT(*) AS dives, '
        'COALESCE(SUM(d.wind_speed), 0.0) AS speed_sum, '
        'COUNT(d.wind_speed) AS speed_dives, '
        'COUNT(CASE WHEN d.wind_speed = 0 THEN 1 END) AS still_dives',
    add: (tally, r) => tally.addWind(
      r.read<String?>('direction'),
      dives: r.read<int>('dives'),
      speedSum: r.read<double>('speed_sum'),
      speedDives: r.read<int>('speed_dives'),
      stillDives: r.read<int>('still_dives'),
    ),
  );

  Future<MapArrows> _mapArrows({
    required String what,
    required String? diverId,
    required DiveFilterState filter,
    required String columns,
    required String select,
    required void Function(MapArrowTallyBuilder tally, QueryRow row) add,
  }) async {
    try {
      final df = _diveFilter(filter, alias: 'd');
      final params = [?diverId, ...df.params];
      final placed = await _mapRingRows('''
        SELECT s.id AS site_id, $select
        FROM dives d
        JOIN dive_sites s ON s.id = d.site_id
        WHERE ${_siteOnMapSql('s')} ${_diverClause(diverId)} ${df.clause}
        GROUP BY s.id, $columns
        ''', params);
      final unplaced = await _mapRingRows('''
        SELECT $select
        FROM dives d
        LEFT JOIN dive_sites s ON s.id = d.site_id
        WHERE ${_siteOffMapSql('s')} ${_diverClause(diverId)} ${df.clause}
        GROUP BY $columns
        ''', params);
      final bySite = <String, MapArrowTallyBuilder>{};
      for (final r in placed) {
        add(bySite[r.read<String>('site_id')] ??= MapArrowTallyBuilder(), r);
      }
      final offMap = MapArrowTallyBuilder();
      for (final r in unplaced) {
        add(offMap, r);
      }
      return MapArrows(
        diverId: diverId,
        bySite: {
          for (final MapEntry(:key, :value) in bySite.entries)
            key: value.build(),
        },
        offMap: offMap.build(),
      );
    } catch (e, stackTrace) {
      _log.error('Failed to get map $what', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  Future<List<QueryRow>> _mapRingRows(String sql, List<Object?> params) => _db
      .customSelect(sql, variables: [for (final p in params) Variable(p)])
      .get();

  /// Every dive in scope at [siteIds]: one site, or a merged mark's.
  Future<List<String>> getMapSitesDiveIds({
    required List<String> siteIds,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) => _mapRingDiveIds(siteIds, diverId, filter);

  /// The dives at [siteIds] with [buddyId] as a counted buddy.
  // stats-scope-exempt: a condition on a dive; _mapRingDiveIds scopes the
  // query it joins
  Future<List<String>> getMapBuddyDiveIds({
    required List<String> siteIds,
    required String buddyId,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) => _mapRingDiveIds(
    siteIds,
    diverId,
    filter,
    where:
        'EXISTS (SELECT 1 FROM dive_buddies db WHERE db.dive_id = d.id '
        'AND db.buddy_id = ? AND ${buddyLinkCountsSql('db')})',
    params: [buddyId],
  );

  /// The dives at [siteIds] with any reading of the current.
  Future<List<String>> getMapCurrentDiveIds({
    required List<String> siteIds,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) => _mapRingDiveIds(
    siteIds,
    diverId,
    filter,
    where:
        '(d.current_direction IN (${_marks(CurrentDirection.values)}) '
        'OR d.current_strength IN (${_marks(CurrentStrength.values)}))',
    params: [
      for (final v in CurrentDirection.values) v.name,
      for (final v in CurrentStrength.values) v.name,
    ],
  );

  /// The dives at [siteIds] with any reading of the wind.
  Future<List<String>> getMapWindDiveIds({
    required List<String> siteIds,
    String? diverId,
    DiveFilterState filter = const DiveFilterState(),
  }) => _mapRingDiveIds(
    siteIds,
    diverId,
    filter,
    where:
        '(d.wind_direction IN (${_marks(CurrentDirection.values)}) '
        'OR d.wind_speed IS NOT NULL)',
    params: [for (final v in CurrentDirection.values) v.name],
  );

  String _marks(List<Object> values) =>
      List.filled(values.length, '?').join(', ');

  Future<List<String>> _mapRingDiveIds(
    List<String> siteIds,
    String? diverId,
    DiveFilterState filter, {
    String where = '1 = 1',
    List<Object?> params = const [],
  }) async {
    if (siteIds.isEmpty) return const [];
    final df = _diveFilter(filter, alias: 'd');
    return _diveIds(
      'SELECT d.id AS id FROM dives d '
      'WHERE d.site_id IN (${_marks(siteIds)}) '
      '${_diverClause(diverId)} ${df.clause} AND $where '
      'ORDER BY d.dive_date_time DESC, d.id',
      [...siteIds, ?diverId, ...df.params, ...params],
    );
  }
}
